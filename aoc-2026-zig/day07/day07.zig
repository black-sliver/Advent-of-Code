// link with -lc, -lz3
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const with_z3 = true;
const with_reals = true;
const simplify_instructions = true;

const z3 = if (!with_z3) struct {} else struct {
    const c = @import("z3_c.zig"); // generate with `zig translate-c /usr/include/z3.h > z3_c.zig`

    const Ast = c.Z3_ast;
    const Config = c.Z3_config;
    const Context = c.Z3_context;
    const Model = c.Z3_model;
    const Solver = c.Z3_solver;
    const Sort = c.Z3_sort;
    const Symbol = c.Z3_symbol;

    const mkConfig = c.Z3_mk_config;
    const delConfig = c.Z3_del_config;

    const mkContext = c.Z3_mk_context;
    const delContext = c.Z3_del_context;

    const mkSolver = c.Z3_mk_solver;
    const solverIncRef = c.Z3_solver_inc_ref;
    const solverDecRef = c.Z3_solver_dec_ref;

    const solverAssert = c.Z3_solver_assert;
    const solverCheck = c.Z3_solver_check;
    const solverGetModel = c.Z3_solver_get_model;
    const solverAssertAndTrack = c.Z3_solver_assert_and_track;
    const solverGetReasonUnknown = c.Z3_solver_get_reason_unknown;

    const mkIntSort = c.Z3_mk_int_sort;
    const mkRealSort = c.Z3_mk_real_sort;
    const mkStringSymbol = c.Z3_mk_string_symbol;
    const mkConst = c.Z3_mk_const;
    const mkInt = c.Z3_mk_int;
    const mkReal = c.Z3_mk_real;
    const mkEq = c.Z3_mk_eq;
    const mkMul = c.Z3_mk_mul;
    const mkAdd = c.Z3_mk_add;

    const modelEval = c.Z3_model_eval;
    const modelIncRef = c.Z3_model_inc_ref;
    const modelDecRef = c.Z3_model_dec_ref;

    const getNumeralInt = c.Z3_get_numeral_int;

    const TRUE = c.Z3_L_TRUE;
    const FALSE = c.Z3_L_FALSE;
};

const Point = struct {
    x: i32,
    y: i32,
};

const Name = [6]u8;

const Op = enum {
    none,
    at,
    from,
    between,
};

const From = struct {
    dist: Point,
    other: Name,
};

const Instruction = union(Op) {
    none: void,
    at: Point,
    from: From,
    between: [2]Name,

    pub fn format(self: Instruction, writer: *std.Io.Writer) !void {
        try writer.writeAll("Instruction{ ");
        switch (self) {
            .none => {},
            .at => |at| {
                _ = try writer.print("at {d},{d}", .{ at.x, at.y });
            },
            .from => |from| {
                _ = try writer.print("{d},{d} from {s}", .{
                    from.dist.x,
                    from.dist.y,
                    toPrintable(&from.other),
                });
            },
            .between => |others| {
                _ = try writer.print("between {s} and {s}", .{
                    toPrintable(&others[0]),
                    toPrintable(&others[1]),
                });
            },
        }
        try writer.writeAll(" }");
    }
};

const InstructionMap = std.AutoHashMap(Name, [3]Instruction);
const Results = std.AutoHashMap(Name, Point);
const Visited = std.AutoHashMap(*const Instruction, void);

fn parseCoords(s: []const u8) !Point {
    var it = std.mem.splitScalar(u8, s, ',');
    const x = it.next() orelse return error.NoX;
    const y = it.next() orelse return error.NoY;
    return .{
        .x = try std.fmt.parseInt(i32, x, 10),
        .y = try std.fmt.parseInt(i32, y, 10),
    };
}

fn toFixed(s: []const u8) Name {
    var res: Name = @splat(0);
    std.debug.assert(s.len <= res.len);
    std.mem.copyForwards(u8, &res, s);
    return res;
}

fn toPrintable(s: *const [6]u8) []const u8 {
    return s[0 .. std.mem.indexOfScalar(u8, s, 0) orelse s.len];
}

fn addInstr(instructions: *InstructionMap, name: Name, instr: Instruction) !void {
    const e = try instructions.getOrPut(name);
    if (!e.found_existing) {
        e.value_ptr.* = .{
            instr,
            .{ .none = undefined },
            .{ .none = undefined },
        };
    } else {
        const n: usize = if (e.value_ptr.*[1] == .none) 1 else 2;
        std.debug.assert(e.value_ptr.*[n] == .none);
        e.value_ptr.*[n] = instr;
    }
}

fn parseLine(instructions: *InstructionMap, line: []const u8) !void {
    var it = std.mem.splitScalar(u8, line, ' ');
    const name = it.next() orelse return error.NoName;
    const fixed_name = toFixed(name);
    if (!std.mem.eql(u8, it.next() orelse return error.NoIs, "is")) return error.NoIs;
    const op = it.next() orelse return error.NoOp;
    if (std.mem.eql(u8, op, "at")) {
        const coords = it.next() orelse return error.NoOther;
        try addInstr(instructions, fixed_name, .{ .at = try parseCoords(coords) });
    } else if (std.mem.eql(u8, op, "between")) {
        var others: [2][6]u8 = undefined;
        others[0] = toFixed(it.next() orelse return error.NoOther);
        if (!std.mem.eql(u8, it.next() orelse return error.NoAnd, "and")) return error.NoAnd;
        others[1] = toFixed(it.next() orelse return error.NoOther);
        try addInstr(instructions, fixed_name, .{ .between = .{
            others[0],
            others[1],
        } });
    } else {
        if (!std.mem.eql(u8, it.next() orelse return error.NoFrom, "from")) return error.NoFrom;
        const other = it.next() orelse return error.NoOther;
        const dist = try parseCoords(op);
        const other_name = toFixed(other);
        try addInstr(instructions, fixed_name, .{
            .from = .{
                .dist = dist,
                .other = other_name,
            },
        });
    }
}

const SolveError = error{
    NotFound,
    OutOfMemory,
};

fn solveInverse(name: Name, instructions: *const InstructionMap, results: *Results, visited: *Visited) SolveError!Point {
    // sadly this is not enough to solve part2, not even if we handle simple deduction of A=B for (A+C)/2 = (B+C)/2
    var it = instructions.iterator();
    while (it.next()) |e| {
        for (e.value_ptr) |*instr| {
            if (instr.* == .none) break;
            if (visited.contains(instr)) continue;
            try visited.put(instr, undefined);
            defer _ = visited.remove(instr);
            switch (instr.*) {
                .from => |from| {
                    if (std.mem.eql(u8, &from.other, &name)) {
                        const p = solveImpl(e.key_ptr.*, instructions, results, visited) catch continue;
                        const res: Point = .{ .x = p.x - from.dist.x, .y = p.y - from.dist.y };
                        try results.put(name, res);
                        return res;
                    }
                },
                .between => |others| {
                    if (std.mem.eql(u8, &others[0], &name)) {
                        // 2 * e.key = this + others[1] => this = 2 * e.key - others[1]
                        const p1 = solveImpl(e.key_ptr.*, instructions, results, visited) catch continue;
                        const p2 = solveImpl(others[1], instructions, results, visited) catch continue;
                        const res: Point = .{ .x = p1.x * 2 - p2.x, .y = p1.y * 2 - p2.y };
                        try results.put(name, res);
                        return res;
                    } else if (std.mem.eql(u8, &others[1], &name)) {
                        // 2 * e.key = this + others[0] => this = 2 * e.key - others[0]
                        const p1 = solveImpl(e.key_ptr.*, instructions, results, visited) catch continue;
                        const p2 = solveImpl(others[0], instructions, results, visited) catch continue;
                        const res: Point = .{ .x = p1.x * 2 - p2.x, .y = p1.y * 2 - p2.y };
                        try results.put(name, res);
                        return res;
                    }
                },
                else => {},
            }
        }
    }
    return SolveError.NotFound;
}

fn solveImpl(name: Name, instructions: *const InstructionMap, results: *Results, visited: *Visited) SolveError!Point {
    if (results.get(name)) |cached| return cached;
    if (instructions.getPtr(name)) |instrs| {
        for (instrs) |*instr| {
            if (instr.* == .none) break;
            if (visited.contains(instr)) continue;
            try visited.put(instr, undefined);
            defer _ = visited.remove(instr);
            switch (instr.*) {
                .none => continue,
                .at => |point| return point,
                .from => |from| {
                    const other_point = solveImpl(from.other, instructions, results, visited) catch continue;
                    const res: Point = .{ .x = other_point.x + from.dist.x, .y = other_point.y + from.dist.y };
                    try results.put(name, res);
                    return res;
                },
                .between => |others| {
                    const a_point = solveImpl(others[0], instructions, results, visited) catch continue;
                    const b_point = solveImpl(others[1], instructions, results, visited) catch continue;
                    const res: Point = .{
                        .x = @divExact(a_point.x + b_point.x, 2),
                        .y = @divExact(a_point.y + b_point.y, 2),
                        // .x = @divFloor(a_point.x + b_point.x, 2),
                        // .y = @divFloor(a_point.y + b_point.y, 2),
                    };
                    try results.put(name, res);
                    return res;
                },
            }
        }
    }
    return solveInverse(name, instructions, results, visited);
}

fn solveSimple(allocator: Allocator, name: []const u8, instructions: *const InstructionMap) !Point {
    var results: Results = .init(allocator);
    defer results.deinit();
    var visited: Visited = .init(allocator);
    defer visited.deinit();
    return solveImpl(toFixed(name), instructions, &results, &visited);
}

fn mkVar(allocator: Allocator, ctx: z3.Context, name: *const Name, axis: u8) !z3.Ast {
    const name_x = try std.fmt.allocPrintSentinel(
        allocator,
        "{s}{c}",
        .{ toPrintable(name), axis },
        0,
    );
    const sort = if (with_reals) z3.mkRealSort(ctx) else z3.mkIntSort(ctx);
    const sym = z3.mkStringSymbol(ctx, name_x);
    return z3.mkConst(ctx, sym, sort);
}

fn getOrPutAst(allocator: Allocator, ctx: z3.Context, name: *const Name, axis: u8, map: *std.AutoHashMap(Name, z3.Ast)) !z3.Ast {
    const e = try map.getOrPut(name.*);
    if (!e.found_existing) {
        e.value_ptr.* = try mkVar(allocator, ctx, name, axis);
    }
    return e.value_ptr.*;
}

fn mkConst(ctx: z3.Context, v: i32) z3.Ast {
    const sort = if (with_reals) z3.mkRealSort(ctx) else z3.mkIntSort(ctx);
    if (with_reals) {
        return z3.mkReal(ctx, v, 1);
    } else {
        return z3.mkInt(ctx, @intCast(v), sort);
    }
}

fn mkMul(allocator: Allocator, ctx: z3.Context, lhs: z3.Ast, rhs: z3.Ast) !z3.Ast {
    const vals = try allocator.alloc(z3.Ast, 2);
    vals[0] = lhs;
    vals[1] = rhs;
    return z3.mkMul(ctx, @intCast(vals.len), vals.ptr);
}

fn mkAdd(allocator: Allocator, ctx: z3.Context, lhs: z3.Ast, rhs: z3.Ast) !z3.Ast {
    const vals = try allocator.alloc(z3.Ast, 2);
    vals[0] = lhs;
    vals[1] = rhs;
    return z3.mkAdd(ctx, @intCast(vals.len), vals.ptr);
}

fn solveZ3Impl(orig_allocator: Allocator, name: []const u8, instructions: *const InstructionMap) !Point {
    var arena: std.heap.ArenaAllocator = .init(orig_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const cfg = z3.mkConfig();
    const ctx = z3.mkContext(cfg);
    defer z3.delContext(ctx);
    z3.delConfig(cfg);
    const solver = z3.mkSolver(ctx);
    z3.solverIncRef(ctx, solver);
    defer z3.solverDecRef(ctx, solver);
    var symbols_x: std.AutoHashMap(Name, z3.Ast) = .init(allocator);
    defer symbols_x.deinit();
    var symbols_y: std.AutoHashMap(Name, z3.Ast) = .init(allocator);
    defer symbols_y.deinit();

    var it = instructions.iterator();
    while (it.next()) |e| {
        const sym_x = try getOrPutAst(allocator, ctx, e.key_ptr, 'x', &symbols_x);
        const sym_y = try getOrPutAst(allocator, ctx, e.key_ptr, 'y', &symbols_y);
        for (e.value_ptr.*) |instr| {
            switch (instr) {
                .at => |pos| {
                    const const_x = mkConst(ctx, pos.x);
                    const const_y = mkConst(ctx, pos.y);
                    const eq_x = z3.mkEq(ctx, sym_x, const_x);
                    const eq_y = z3.mkEq(ctx, sym_y, const_y);
                    z3.solverAssert(ctx, solver, eq_x);
                    z3.solverAssert(ctx, solver, eq_y);
                },
                .between => |others| {
                    // 2x lhs = others[0] + others[1]
                    const other0_x = try getOrPutAst(allocator, ctx, &others[0], 'x', &symbols_x);
                    const other0_y = try getOrPutAst(allocator, ctx, &others[0], 'y', &symbols_y);
                    const other1_x = try getOrPutAst(allocator, ctx, &others[1], 'x', &symbols_x);
                    const other1_y = try getOrPutAst(allocator, ctx, &others[1], 'y', &symbols_y);
                    const two = mkConst(ctx, 2);
                    const two_x = try mkMul(allocator, ctx, two, sym_x);
                    const two_y = try mkMul(allocator, ctx, two, sym_y);
                    const plus_x = try mkAdd(allocator, ctx, other0_x, other1_x);
                    const plus_y = try mkAdd(allocator, ctx, other0_y, other1_y);
                    const eq_x = z3.mkEq(ctx, two_x, plus_x);
                    const eq_y = z3.mkEq(ctx, two_y, plus_y);
                    z3.solverAssert(ctx, solver, eq_x);
                    z3.solverAssert(ctx, solver, eq_y);
                },
                .from => |from| {
                    // lhs = rhs + const
                    const other_x = try getOrPutAst(allocator, ctx, &from.other, 'x', &symbols_x);
                    const other_y = try getOrPutAst(allocator, ctx, &from.other, 'y', &symbols_y);
                    const dist_x = mkConst(ctx, from.dist.x);
                    const dist_y = mkConst(ctx, from.dist.y);
                    const plus_x = try mkAdd(allocator, ctx, other_x, dist_x);
                    const plus_y = try mkAdd(allocator, ctx, other_y, dist_y);
                    const eq_x = z3.mkEq(ctx, sym_x, plus_x);
                    const eq_y = z3.mkEq(ctx, sym_y, plus_y);
                    z3.solverAssert(ctx, solver, eq_x);
                    z3.solverAssert(ctx, solver, eq_y);
                },
                .none => {},
            }
        }
    }

    const search_x = symbols_x.get(toFixed(name)) orelse return error.MissingSymbol;
    const search_y = symbols_y.get(toFixed(name)) orelse return error.MissingSymbol;
    const solved = z3.solverCheck(ctx, solver);
    if (solved == z3.FALSE) {
        return error.Unsatisfied;
    }
    if (solved != z3.TRUE) {
        const msg = z3.solverGetReasonUnknown(ctx, solver);
        std.debug.print("Warning: {s}\n", .{msg});
    }
    const model = z3.solverGetModel(ctx, solver);
    z3.modelIncRef(ctx, model);
    defer z3.modelDecRef(ctx, model);
    var res_x: z3.Ast = null;
    var res_y: z3.Ast = null;
    var res: Point = .{ .x = 0, .y = 0 };
    if (z3.modelEval(ctx, model, search_x, true, &res_x)) {
        var v: c_int = 0;
        if (z3.getNumeralInt(ctx, res_x, &v)) {
            res.x = v;
        } else {
            return error.XIsNotInteger;
        }
    } else {
        return error.XIsNotSolved;
    }
    if (z3.modelEval(ctx, model, search_y, true, &res_y)) {
        var v: c_int = 0;
        if (z3.getNumeralInt(ctx, res_y, &v)) {
            res.y = v;
        } else {
            return error.YIsNotInteger;
        }
    } else {
        return error.YIsNotSolved;
    }
    return res;
}

fn findConnected(name: Name, all: *const InstructionMap, res: *InstructionMap) !void {
    if (res.contains(name)) return;
    if (all.get(name)) |instrs| {
        try res.put(name, instrs);
        for (instrs) |instr| {
            switch (instr) {
                .none => {},
                .at => {},
                .from => |from| {
                    try findConnected(from.other, all, res);
                },
                .between => |others| {
                    try findConnected(others[0], all, res);
                    try findConnected(others[1], all, res);
                },
            }
        }
    }
    var it = all.iterator();
    while (it.next()) |e| {
        for (e.value_ptr) |instr| {
            switch (instr) {
                .from => |from| {
                    if (std.mem.eql(u8, &name, &from.other)) {
                        try findConnected(e.key_ptr.*, all, res);
                        break;
                    }
                },
                .between => |others| {
                    if (std.mem.eql(u8, &name, &others[0])) {
                        try findConnected(e.key_ptr.*, all, res);
                        break;
                    }
                    if (std.mem.eql(u8, &name, &others[1])) {
                        try findConnected(e.key_ptr.*, all, res);
                        break;
                    }
                },
                else => {},
            }
        }
    }
}

fn onlyRelevant(allocator: Allocator, name: Name, all: *const InstructionMap) !InstructionMap {
    var res = InstructionMap.init(allocator);
    try findConnected(name, all, &res);
    return res;
}

fn solveComplicated(allocator: Allocator, name: []const u8, instructions: *const InstructionMap) !Point {
    if (with_z3 and simplify_instructions) {
        var reduced = try onlyRelevant(allocator, toFixed(name), instructions);
        defer reduced.deinit();
        return solveZ3Impl(allocator, name, &reduced);
    } else if (with_z3) {
        return solveZ3Impl(allocator, name, instructions);
    } else {
        return solveSimple(allocator, name, instructions);
    }
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buf: [36]u8 = undefined;
    var outw = Io.File.stdout().writer(io, &stdout_buf);
    const stdout = &outw.interface;
    defer stdout.flush() catch {};

    //const allocator = init.gpa;
    const allocator = init.arena.allocator();

    var read_buf: [1024]u8 = undefined;
    var file = try std.Io.Dir.cwd().openFile(io, "input.txt", .{ .mode = .read_only });
    defer file.close(io);
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;

    var instructions: InstructionMap = .init(allocator);
    defer instructions.deinit();

    while (try reader.takeDelimiter('\n')) |line| {
        try parseLine(&instructions, line);
    }

    const result1 = try solveSimple(allocator, "SHOVEL", &instructions);
    try stdout.print("Part1: {d},{d}\n", .{ result1.x, result1.y });

    const result2 = try solveComplicated(allocator, "X", &instructions);
    try stdout.print("Part2: {d},{d}\n", .{ result2.x, result2.y });
}

test "sample" {
    const allocator = std.testing.allocator;
    const input = .{
        "A is at 10606,13707",
        "B is +17,-161 from A",
        "C is -91,+60 from D",
        "E is at 10379,13888",
        "G is +0,-0 from H",
        "SHOVEL is between F and C",
        "F is at 9960,13817",
        "D is between E and B",
    };
    var instructions: InstructionMap = .init(allocator);
    defer instructions.deinit();
    inline for (input) |line| {
        try parseLine(&instructions, line);
    }
    const res = try solveSimple(allocator, "SHOVEL", &instructions);
    try std.testing.expectEqual(10185, res.x);
    try std.testing.expectEqual(13797, res.y);
    if (with_z3) {
        const res2 = try solveComplicated(allocator, "SHOVEL", &instructions);
        try std.testing.expectEqual(res.x, res2.x);
        try std.testing.expectEqual(res.y, res2.y);
    }
}

test "complicated" {
    const allocator = std.testing.allocator;
    const input = .{
        "A is at 0,0",
        "A is between B and F",
        "C is +1,+1 from B",
        "D is between C and E",
        "E is +1,+1 from F",
    };
    var instructions: InstructionMap = .init(allocator);
    defer instructions.deinit();
    inline for (input) |line| {
        try parseLine(&instructions, line);
    }
    const res = try solveComplicated(allocator, "D", &instructions);
    try std.testing.expectEqual(res.x, 1);
    try std.testing.expectEqual(res.y, 1);
}
