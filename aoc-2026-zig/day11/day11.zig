const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const Op = enum {
    add,
    sub,
};

const Comp = enum {
    always,
    greater,
    less,
};

const Cond = union(Comp) {
    always: void,
    greater: i64,
    less: i64,
};

const Range = struct {
    min: i64,
    max: i64,

    pub fn overlaps(self: *const Range, other: Range) bool {
        return (other.min <= self.max + 1 and self.min <= other.max + 1);
    }

    pub fn merge(self: *Range, other: Range) void {
        self.min = @min(self.min, other.min);
        self.max = @max(self.max, other.max);
    }
};

const Ins = struct {
    op: Op,
    imm: i64,
    cond: Cond,

    pub fn apply(self: *const Ins, acc: i64) i64 {
        switch (self.cond) {
            .always => {},
            .less => |cmp| {
                if (acc >= cmp) return acc;
            },
            .greater => |cmp| {
                if (acc <= cmp) return acc;
            },
        }
        return switch (self.op) {
            .add => self.imm + acc,
            .sub => self.imm - acc,
        };
    }

    pub fn unapplyAlwaysInplace(self: *const Ins, range: *Range) void {
        switch (self.op) {
            .add => {
                range.min = range.min - self.imm;
                range.max = range.max - self.imm;
            },
            .sub => {
                const old_max = range.max;
                range.max = self.imm - range.min;
                range.min = self.imm - old_max;
            },
        }
    }

    pub fn unapplyAlways(self: *const Ins, range: Range) Range {
        var res = range;
        self.unapplyAlwaysInplace(&res);
        return res;
    }

    pub fn unapply(self: *const Ins, allocator: Allocator, ranges: *std.ArrayList(Range)) !void {
        if (self.cond == .always) {
            for (ranges.items) |*range| {
                self.unapplyAlwaysInplace(range);
            }
        } else {
            var cleanup = false;
            var n = ranges.items.len;
            for (0..n) |i| {
                var range = ranges.items[i];
                var prev = self.unapplyAlways(range);
                if (self.cond == .less) {
                    // TODO: optimize here for always taken and never taken?
                    prev.max = @min(prev.max, self.cond.less - 1);
                    range.min = @max(range.min, self.cond.less);
                } else if (self.cond == .greater) {
                    prev.min = @max(prev.min, self.cond.greater + 1);
                    range.max = @min(range.max, self.cond.greater);
                }
                // check split
                if (prev.min <= prev.max and range.min <= range.max) {
                    // both survived
                    ranges.items[i] = range;
                    try ranges.append(allocator, prev);
                } else if (prev.min <= prev.max) {
                    // only prev survived
                    ranges.items[i] = prev;
                } else {
                    ranges.items[i] = range; // may be empty range, cleanup later
                    cleanup = true;
                }
            }
            // cleanup
            if (cleanup) {
                // only need to check the first n, not all
                var i: usize = 0;
                while (i < n) {
                    if (ranges.items[i].min > ranges.items[i].max) {
                        _ = ranges.swapRemove(i);
                        if (n >= ranges.items.len) n = ranges.items.len;
                    } else {
                        i += 1;
                    }
                }
            }
            // merge
            // FIXME: this is very slow for the real input :( - TODO: keep the ranges sorted?
            n = ranges.items.len;
            for (0..n - 1) |i| {
                for (i + 1..n) |j| {
                    const back_idx = n - 1 - i;
                    const front_idx = n - 1 - j;
                    const back_range = ranges.items[back_idx];
                    var front_range = &ranges.items[front_idx];
                    if (front_range.overlaps(back_range)) {
                        front_range.merge(back_range);
                        _ = ranges.swapRemove(back_idx);
                        break;
                    }
                }
            }
        }
    }

    pub fn fromLine(line: []const u8) !Ins {
        var part_it = std.mem.splitSequence(u8, line[6..], " if ");
        var action = part_it.first();
        var res: Ins = .{
            .op = if (action[4] == '+') .add else .sub,
            .imm = 0,
            .cond = .{ .always = undefined },
        };
        if (res.op == .add) {
            res.imm = try std.fmt.parseInt(i64, action[6..], 10);
        } else {
            const end = std.mem.findScalar(u8, action, ' ') orelse return error.InvalidAction;
            res.imm = try std.fmt.parseInt(i64, action[0..end], 10);
        }
        if (part_it.next()) |condition| {
            const condition_val = try std.fmt.parseInt(i64, condition[6..], 10);
            if (condition[4] == '<') {
                res.cond = .{ .less = condition_val };
            } else {
                res.cond = .{ .greater = condition_val };
            }
        }
        return res;
    }
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buf: [38]u8 = undefined;
    var outw = Io.File.stdout().writer(io, &stdout_buf);
    const stdout = &outw.interface;
    defer stdout.flush() catch {};

    const allocator = init.gpa;
    //const allocator = init.arena.allocator();

    var read_buf: [4096]u8 = undefined;
    var file = try std.Io.Dir.cwd().openFile(io, "input.txt", .{ .mode = .read_only });
    defer file.close(io);
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;

    var instrs: std.ArrayList(Ins) = .empty;
    defer instrs.deinit(allocator);

    var acc: i64 = 2026;
    while (try reader.takeDelimiter('\n')) |line| {
        const ins = try Ins.fromLine(line);
        acc = ins.apply(acc);
        try instrs.append(allocator, ins);
    }

    const result1 = acc;
    try stdout.print("Part1: {d}\n", .{result1});
    try stdout.flush();

    var ranges: std.ArrayList(Range) = try .initCapacity(allocator, 1 + instrs.items.len);
    defer ranges.deinit(allocator);

    ranges.appendAssumeCapacity(.{ .min = 2026, .max = 2026 });
    var it = std.mem.reverseIterator(instrs.items);
    while (it.next()) |ins| {
        try ins.unapply(allocator, &ranges);
    }

    var result2: i64 = 0;
    for (ranges.items) |range| {
        result2 += range.max - range.min + 1;
    }
    try stdout.print("Part2: {d}\n", .{result2});
}

test "overlap" {
    const r12 = Range{ .min = 1, .max = 2 };
    const r23 = Range{ .min = 2, .max = 3 };
    const r34 = Range{ .min = 3, .max = 4 };
    const r45 = Range{ .min = 4, .max = 5 };
    const r06 = Range{ .min = 0, .max = 6 };
    try std.testing.expect(r12.overlaps(r23));
    try std.testing.expect(r23.overlaps(r12));
    try std.testing.expect(r12.overlaps(r34));
    try std.testing.expect(r34.overlaps(r12));
    try std.testing.expect(!r12.overlaps(r45));
    try std.testing.expect(!r45.overlaps(r12));
    try std.testing.expect(r23.overlaps(r06));
    try std.testing.expect(r06.overlaps(r23));
}

test "merge" {
    var r1 = Range{ .min = 1, .max = 2 };
    r1.merge(.{ .min = 3, .max = 4 });
    try std.testing.expectEqualDeep(r1, Range{ .min = 1, .max = 4 });
    r1.merge(.{ .min = 0, .max = 0 });
    try std.testing.expectEqualDeep(r1, Range{ .min = 0, .max = 4 });
    r1.merge(.{ .min = -1, .max = 5 });
    try std.testing.expectEqualDeep(r1, Range{ .min = -1, .max = 5 });
    r1.merge(.{ .min = 0, .max = 4 });
    try std.testing.expectEqualDeep(r1, Range{ .min = -1, .max = 5 });
}

test "sample" {
    const allocator = std.testing.allocator;
    const input = .{
        "acc = acc + 48 if acc < 460",
        "acc = 1538 - acc",
        "acc = 2109 - acc if acc > 1055",
        "acc = acc + 513",
        "acc = acc + -8 if acc > 1554",
        "acc = 3937 - acc",
        "acc = 4773 - acc if acc > 2385",
        "acc = acc + 1 if acc > 2380",
        "acc = 4765 - acc if acc < 2382",
        "acc = acc + -1 if acc < 2384",
        "acc = 4769 - acc if acc < 2385",
        "acc = acc + -359",
    };
    var instrs: std.ArrayList(Ins) = try .initCapacity(allocator, input.len);
    defer instrs.deinit(allocator);
    inline for (input) |line| {
        const ins = try Ins.fromLine(line);
        try instrs.append(allocator, ins);
    }

    var acc: i64 = 2026;
    for (instrs.items) |ins| {
        acc = ins.apply(acc);
    }
    try std.testing.expectEqual(3545, acc);

    var ranges: std.ArrayList(Range) = try .initCapacity(allocator, 1);
    defer ranges.deinit(allocator);
    ranges.appendAssumeCapacity(.{ .min = 2026, .max = 2026 });
    var it = std.mem.reverseIterator(instrs.items);
    while (it.next()) |ins| {
        try ins.unapply(allocator, &ranges);
    }
    var numbers: i64 = 0;
    for (ranges.items) |range| {
        numbers += range.max - range.min + 1;
    }
    try std.testing.expectEqual(40, numbers);
}
