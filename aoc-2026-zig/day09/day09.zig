// I have considered switching to nets, but it turned out to work this way.
// It's just a lot of code.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const conn_bit_alignment = 8;
// NOTE: Non-LLVM backend generates bad code for Conn (tiles) being only 4 bits.
//       LLVM seems to generate faster code for Conn (tiles) being 8 bits, so always use 8 bits.
//       Otherwise we could switch on `builtin.zig_backend == .stage2_llvm`.

const Conn = packed struct(@Int(.unsigned, conn_bit_alignment)) {
    left: bool = false,
    right: bool = false,
    above: bool = false,
    below: bool = false,
    _reserved: @Int(.unsigned, conn_bit_alignment - 4) = 0,

    const horizontal: Conn = .{ .left = true, .right = true };
    const vertical: Conn = .{ .above = true, .below = true };
    const br: Conn = .{ .below = true, .right = true };
    const bl: Conn = .{ .below = true, .left = true };
    const ar: Conn = .{ .above = true, .right = true };
    const al: Conn = .{ .above = true, .left = true };
    const obstruction: Conn = .{};
    const damaged: Conn = .{ .above = true, .below = true, .left = true, .right = true };
    // for print only
    const alb: Conn = .{ .above = true, .left = true, .below = true };
    const arb: Conn = .{ .above = true, .right = true, .below = true };
    const alr: Conn = .{ .above = true, .left = true, .right = true };
    const blr: Conn = .{ .below = true, .left = true, .right = true };

    pub fn valid(self: Conn) bool {
        return switch (self) {
            horizontal, vertical, br, bl, ar, al, obstruction => true,
            else => false,
        };
    }

    pub fn impossible(self: Conn) bool {
        return switch (self) {
            Dir.left, Dir.right, Dir.up, Dir.down => true,
            else => false,
        };
    }
};

const Dir = struct {
    const up: Conn = .{ .above = true };
    const down: Conn = .{ .below = true };
    const left: Conn = .{ .left = true };
    const right: Conn = .{ .right = true };
};

const PCB = struct {
    tiles: []Conn,
    width: usize,

    const empty: PCB = .{ .tiles = &.{}, .width = 0 };

    pub fn deinit(self: *PCB, allocator: Allocator) void {
        if (self.width == 0) return;
        allocator.free(self.tiles);
        self.* = .empty;
    }

    fn get(self: *const PCB, x: usize, y: usize) Conn {
        return self.tiles[y * self.width + x];
    }

    fn getPtr(self: *PCB, x: usize, y: usize) *Conn {
        return &self.tiles[y * self.width + x];
    }

    fn put(self: *PCB, x: usize, y: usize, tile: Conn) void {
        self.tiles[y * self.width + x] = tile;
    }

    fn getNeighbors(self: *const PCB, x: usize, y: usize) [4]Conn {
        const width = self.width;
        const height = @divExact(self.tiles.len, width);
        return .{
            if (x > 0) self.get(x - 1, y) else Conn{},
            if (x < width - 1) self.get(x + 1, y) else Conn{},
            if (y > 0) self.get(x, y - 1) else Conn{},
            if (y < height - 1) self.get(x, y + 1) else Conn{},
        };
    }

    fn putNeighbors(self: *PCB, x: usize, y: usize, neighbors: [4]Conn) void {
        const width = self.width;
        const height = @divExact(self.tiles.len, width);
        if (x > 0) self.put(x - 1, y, neighbors[0]);
        if (x < width - 1) self.put(x + 1, y, neighbors[1]);
        if (y > 0) self.put(x, y - 1, neighbors[2]);
        if (y < height - 1) self.put(x, y + 1, neighbors[3]);
    }

    /// Update direct neighbors and return true if valid, false otherwise.
    /// Restoring the original (valid) state is up to the caller.
    fn updateDirectNeighbors(self: *PCB, x: usize, y: usize) bool {
        const width = self.width;
        const height = @divExact(self.tiles.len, width);
        const tile = self.get(x, y);
        if (x > 0 and !tile.left) {
            self.getPtr(x - 1, y).right = false;
            if (self.get(x - 1, y).impossible()) return false;
        }
        if (x < width - 1 and !tile.right) {
            self.getPtr(x + 1, y).left = false;
            if (self.get(x + 1, y).impossible()) return false;
        }
        if (y > 0 and !tile.above) {
            self.getPtr(x, y - 1).below = false;
            if (self.get(x, y - 1).impossible()) return false;
        }
        if (y < height - 1 and !tile.below) {
            self.getPtr(x, y + 1).above = false;
            if (self.get(x, y + 1).impossible()) return false;
        }
        return true;
    }

    fn countObstructions(self: *const PCB) usize {
        var res: usize = 0;
        for (self.tiles) |tile| {
            if (tile == Conn.obstruction)
                res += 1;
        }
        return res;
    }

    fn countUndecided(self: *const PCB) usize {
        var res: usize = 0;
        for (self.tiles) |tile| {
            if (!tile.valid())
                res += 1;
        }
        return res;
    }

    /// Helper to detect if a placement forms a loop (that is probably invalid)
    fn isInvalid(self: *const PCB, start_x: usize, start_y: usize, from_x: usize, from_y: usize, dir: Conn) bool {
        // TODO: detect if loop is actually valid and PCB is solved.
        var to_x = from_x;
        var to_y = from_y;
        var from_dir: Conn = .{};
        switch (dir) {
            Dir.left => {
                to_x -= 1;
                from_dir = Dir.right;
            },
            Dir.right => {
                to_x += 1;
                from_dir = Dir.left;
            },
            Dir.up => {
                to_y -= 1;
                from_dir = Dir.down;
            },
            Dir.down => {
                to_y += 1;
                from_dir = Dir.up;
            },
            else => unreachable,
        }
        if (to_x == start_x and to_y == start_y) return true;
        const to_tile = self.get(to_x, to_y);
        if (!to_tile.valid()) return false; // undecided - we are lazy with checking in the outer loop
        const new_dirs: Conn = @fromBackingInt(@backingInt(to_tile) ^ @backingInt(from_dir));
        var new_dir = Conn{};
        if (new_dirs.left and self.get(to_x - 1, to_y).valid()) {
            new_dir = Dir.left;
        } else if (new_dirs.right and self.get(to_x + 1, to_y).valid()) {
            new_dir = Dir.right;
        } else if (new_dirs.above and self.get(to_x, to_y - 1).valid()) {
            new_dir = Dir.up;
        } else if (new_dirs.below and self.get(to_x, to_y + 1).valid()) {
            new_dir = Dir.down;
        } else {
            return false; // unknown
        }
        return self.isInvalid(start_x, start_y, to_x, to_y, new_dir);
    }

    pub fn parseLine(self: *PCB, allocator: Allocator, y: usize, line: []const u8) !void {
        if (line.len == 0) return error.InvalidLine;
        if (y >= line.len) return error.ExpectedSquare;
        if (self.width == 0) {
            std.debug.assert(y == 0);
            self.tiles = try allocator.alloc(Conn, line.len * line.len); // assume square
            self.width = line.len;
            @memset(self.tiles, Conn.obstruction);
        } else if (line.len != self.width) {
            return error.InconsistentWidth;
        }
        for (line, 0..) |c, x| {
            self.tiles[y * self.width + x] = switch (c) {
                '#' => Conn.obstruction,
                '.' => Conn.damaged,
                '|' => Conn.vertical,
                '-' => Conn.horizontal,
                'F' => Conn.br,
                '7' => Conn.bl,
                'L' => Conn.ar,
                'J' => Conn.al,
                else => {
                    return error.InvalidSymbol;
                },
            };
        }
    }

    pub fn printTime(self: *const PCB) usize {
        var res: usize = 0;
        const width = self.width;
        const height = @divExact(self.tiles.len, width);
        for (0..height) |y| {
            for (0..width) |x| {
                const tile = self.get(x, y);
                const tile_cost: usize = switch (tile) {
                    Conn.vertical => 2,
                    Conn.horizontal => 3,
                    Conn.br => 5,
                    Conn.bl => 7,
                    Conn.ar => 11,
                    Conn.al => 13,
                    else => continue,
                };
                res += (1 + x * 1000 + y) * tile_cost;
            }
        }
        return res;
    }

    pub fn print(self: *const PCB) void {
        const width = self.width;
        const height = @divExact(self.tiles.len, width);
        for (0..height) |y| {
            for (0..width) |x| {
                std.debug.print("{s}", .{
                    switch (self.get(x, y)) {
                        Conn.obstruction => "#",
                        Conn.damaged => "\x1b[31m.\x1b[0m",
                        Conn.horizontal => "-",
                        Conn.vertical => "|",
                        Conn.br => "F",
                        Conn.bl => "7",
                        Conn.ar => "L",
                        Conn.al => "J",
                        Conn.arb => "\x1b[31m>\x1b[0m",
                        Conn.alb => "\x1b[31m<\x1b[0m",
                        Conn.alr => "\x1b[31m^\x1b[0m",
                        Conn.blr => "\x1b[31mv\x1b[0m",
                        else => "\x1b[31m?\x1b[0m",
                    },
                });
            }
            std.debug.print("\n", .{});
        }
        std.debug.print("\n", .{});
    }

    pub fn repairPartially(self: *PCB) void {
        const width = self.width;
        const height = @divExact(self.tiles.len, width);
        var changed: bool = true;
        while (changed) { // instead of looping, we could also maybe follow the changes? :thinking:
            changed = false;
            for (0..height) |y| {
                for (0..width) |x| {
                    const tile = self.get(x, y);
                    if (tile.valid()) continue;
                    const required: Conn = .{
                        .left = x > 0 and self.get(x - 1, y).right and self.get(x - 1, y).valid(),
                        .right = x < width - 1 and self.get(x + 1, y).left and self.get(x + 1, y).valid(),
                        .above = y > 0 and self.get(x, y - 1).below and self.get(x, y - 1).valid(),
                        .below = y < height - 1 and self.get(x, y + 1).above and self.get(x, y + 1).valid(),
                    };
                    // NOTE: the previous implementation generated bad code here for the non-llvm backend!
                    const new_tile = if (required != Conn.obstruction and required.valid()) required else Conn{
                        .left = x > 0 and self.get(x - 1, y).right,
                        .right = x < width - 1 and self.get(x + 1, y).left,
                        .above = y > 0 and self.get(x, y - 1).below,
                        .below = y < height - 1 and self.get(x, y + 1).above,
                    };
                    if (new_tile == tile) continue;
                    self.put(x, y, new_tile);
                    changed = true;
                }
            }
        }
    }

    fn repairMore(self: *PCB) bool {
        const width = self.width;
        const height = @divExact(self.tiles.len, width);
        var changed = false;
        // 1. find simple loops in groups of 2x2
        for (0..height) |y| {
            for (0..width) |x| {
                const tile = self.get(x, y);
                if (tile == Conn.al) {
                    std.debug.assert(y > 0 and x > 0);
                    var left = self.get(x - 1, y);
                    var above = self.get(x, y - 1);
                    var diag = self.get(x - 1, y - 1);
                    if (left == Conn.ar) {
                        // ..
                        // LJ
                        if (above.left) {
                            std.debug.assert(diag.right);
                            above.left = false;
                            diag.right = false;
                            self.put(x, y - 1, above);
                            self.put(x - 1, y - 1, diag);
                            changed = true;
                        }
                    }
                    if (above == Conn.bl) {
                        // .7
                        // .J
                        if (left.above) {
                            std.debug.assert(diag.below);
                            left.above = false;
                            diag.below = false;
                            self.put(x - 1, y, left);
                            self.put(x - 1, y - 1, diag);
                            changed = true;
                        }
                    }
                }
                if (tile == Conn.br) {
                    std.debug.assert(y < height - 1 and x < width - 1);
                    var right = self.get(x + 1, y);
                    var below = self.get(x, y + 1);
                    var diag = self.get(x + 1, y + 1);
                    if (right == Conn.bl) {
                        // F7
                        // ..
                        if (below.right) {
                            std.debug.assert(diag.left);
                            below.right = false;
                            diag.left = false;
                            self.put(x, y + 1, below);
                            self.put(x + 1, y + 1, diag);
                            changed = true;
                        }
                    }
                    if (below == Conn.ar) {
                        // F.
                        // L.
                        if (right.below) {
                            std.debug.assert(diag.above);
                            right.below = false;
                            diag.above = false;
                            self.put(x + 1, y, right);
                            self.put(x + 1, y + 1, diag);
                            changed = true;
                        }
                    }
                }
            }
        }
        if (changed) {
            self.repairPartially(); // or instead update neighbors recursively as we go
            return changed;
        }
        // 2. find simple loops in groups of 2 x n and n x 2 - NOTE: this could be merged with 1.
        for (0..height) |y| {
            for (0..width) |x| {
                const tile = self.get(x, y);
                if (tile == Conn.br) {
                    const right = self.get(x + 1, y);
                    const below = self.get(x, y + 1);
                    const diag = self.get(x + 1, y + 1);
                    if (right == Conn.bl and below == Conn.vertical and diag == Conn.vertical) {
                        // F7
                        // ||
                        var y1 = y + 2;
                        while (y1 < height) : (y1 += 1) {
                            var left1 = self.get(x, y1);
                            var right1 = self.get(x + 1, y1);
                            if (left1.right) {
                                // would create a loop
                                left1.right = false;
                                right1.left = false;
                                self.put(x, y1, left1);
                                self.put(x + 1, y1, right1);
                                changed = true;
                            }
                            if (left1.left or right1.right) break;
                        }
                    }
                    if (below == Conn.ar and right == Conn.horizontal and diag == Conn.horizontal) {
                        // F-.
                        // L-.
                        var x1 = x + 2;
                        while (x1 < width) : (x1 += 1) {
                            var top1 = self.get(x1, y);
                            var bottom1 = self.get(x1, y + 1);
                            if (top1.below) {
                                // would create a loop
                                top1.below = false;
                                bottom1.above = false;
                                self.put(x1, y, top1);
                                self.put(x1, y + 1, bottom1);
                                changed = true;
                            }
                            if (bottom1.below or top1.above) break;
                        }
                    }
                }
                if (tile == Conn.al) {
                    const left = self.get(x - 1, y);
                    const above = self.get(x, y - 1);
                    const diag = self.get(x - 1, y - 1);
                    if (left == Conn.ar and above == Conn.vertical and diag == Conn.vertical) {
                        // ||
                        // LJ
                        var y1 = y - 1;
                        while (y1 > 0) {
                            y1 -= 1;
                            var right1 = self.get(x, y1);
                            var left1 = self.get(x - 1, y1);
                            if (right1.left) {
                                // would create a loop
                                right1.left = false;
                                left1.right = false;
                                self.put(x, y1, right1);
                                self.put(x - 1, y1, left1);
                                changed = true;
                            }
                            if (right1.right or left1.left) break;
                        }
                    }
                    if (above == Conn.bl and left == Conn.horizontal and diag == Conn.horizontal) {
                        // .-7
                        // .-J
                        var x1 = x - 1;
                        while (x1 > 0) {
                            x1 -= 1;
                            var bottom1 = self.get(x1, y);
                            var top1 = self.get(x1, y - 1);
                            if (bottom1.above) {
                                // would create a loop
                                bottom1.above = false;
                                top1.below = false;
                                self.put(x1, y, bottom1);
                                self.put(x1, y - 1, top1);
                                changed = true;
                            }
                            if (top1.above or bottom1.below) break;
                        }
                    }
                }
            }
        }
        if (changed) {
            self.repairPartially(); // or instead update neighbors recursively as we go
            return changed;
        }
        // 3. find big loops
        // NOTE: doing this without allocations limits what we can do. We have to undo all invalid changes to tiles.
        for (0..height) |y| {
            for (0..width) |x| {
                var tile = self.get(x, y);
                if (tile == Conn.damaged or tile.valid()) continue;
                if (tile.right) {
                    // horizontal
                    const right = self.get(x + 1, y);
                    std.debug.assert(right.left);
                    if (!right.valid()) {
                        // check if placing a horizontal connection would create a loop
                        if (tile.left and self.get(x - 1, y).valid()) {
                            // connect to left
                            self.put(x, y, Conn.horizontal);
                        } else if (tile.above and self.get(x, y - 1).valid()) {
                            // connect to top
                            self.put(x, y, Conn.ar);
                        } else if (tile.below and self.get(x, y + 1).valid()) {
                            // connect to bottom
                            self.put(x, y, Conn.br);
                        }
                        if (right.right and self.get(x + 2, y).valid()) {
                            // connect to right
                            self.put(x + 1, y, Conn.horizontal);
                        } else if (right.above and self.get(x + 1, y - 1).valid()) {
                            // connect to right
                            self.put(x + 1, y, Conn.al);
                        } else if (right.below and self.get(x + 1, y + 1).valid()) {
                            // connect to bottom
                            self.put(x + 1, y, Conn.bl);
                        }
                        const invalid = self.isInvalid(x, y, x, y, Dir.right);
                        // restore
                        self.put(x, y, tile);
                        self.put(x + 1, y, right);
                        // if it formed a loop, make that connection invalid
                        if (invalid) {
                            self.getPtr(x, y).right = false;
                            self.getPtr(x + 1, y).left = false;
                            changed = true;
                            continue; // don't (have to) check vertical
                        }
                    }
                }
                if (y < height - 1 and tile.below) {
                    // vertical
                    const below = self.get(x, y + 1);
                    std.debug.assert(below.above);
                    if (!below.valid()) {
                        // check if placing a vertical connection would create a loop
                        if (tile.left and self.get(x - 1, y).valid()) {
                            // connect to left
                            self.put(x, y, Conn.bl);
                        } else if (tile.right and self.get(x + 1, y).valid()) {
                            // connect to right
                            self.put(x, y, Conn.br);
                        } else if (tile.above and self.get(x, y - 1).valid()) {
                            // connect to top
                            self.put(x, y, Conn.vertical);
                        }
                        if (below.left and self.get(x - 1, y + 1).valid()) {
                            // connect to left
                            self.put(x, y + 1, Conn.al);
                        } else if (below.right and self.get(x + 1, y + 1).valid()) {
                            // connect to right
                            self.put(x, y + 1, Conn.ar);
                        } else if (below.below and self.get(x, y + 2).valid()) {
                            // connect to bottom
                            self.put(x, y + 1, Conn.vertical);
                        }
                        const invalid = self.isInvalid(x, y, x, y, Dir.down);
                        // restore
                        self.put(x, y, tile);
                        self.put(x, y + 1, below);
                        // if it formed a loop, make that connection invalid
                        if (invalid) {
                            self.getPtr(x, y).below = false;
                            self.getPtr(x, y + 1).above = false;
                            changed = true;
                        }
                    }
                }
            }
        }
        if (changed) {
            self.repairPartially(); // or instead update neighbors recursively as we go
        }
        return changed;
    }

    fn repairFullyAttempt(self: *PCB, x: u32, y: u32, steps: usize, dir: Conn) !bool {
        if (steps == 0 and x == 0 and y == 0) {
            return true; // done
        }
        if (steps == 0) {
            return false; // loop
        }
        var new_x = x;
        var new_y = y;
        var from: Conn = .{};
        switch (dir) {
            Dir.left => {
                new_x -= 1;
                from = Dir.right;
            },
            Dir.right => {
                new_x += 1;
                from = Dir.left;
            },
            Dir.up => {
                new_y -= 1;
                from = Dir.down;
            },
            Dir.down => {
                new_y += 1;
                from = Dir.up;
            },
            else => unreachable,
        }
        const tile = self.get(new_x, new_y);
        std.debug.assert(@backingInt(tile) & @backingInt(from) != 0); // dead ends should be caught earlier
        const new_dirs: Conn = @fromBackingInt(@backingInt(tile) ^ @backingInt(from));
        if (!tile.valid()) {
            const neighbors = self.getNeighbors(new_x, new_y);
            // multiple directions possible
            // NOTE: we could capture, update and restore a 3x3 region as well
            // NOTE: to make this (even) faster, we'd need to create a copy of all tiles, I think?
            inline for (@typeInfo(Conn).@"struct".field_names) |field| {
                // iterate over all 4 directions, field is left, right, above or below
                if (field.len == 9) continue; // "_reserved"
                if (@field(new_dirs, field)) {
                    var new_dir = Conn{};
                    @field(new_dir, field) = true;
                    const new_tile: Conn = @fromBackingInt(@backingInt(new_dir) | @backingInt(from));
                    self.put(new_x, new_y, new_tile);
                    const ok = self.updateDirectNeighbors(new_x, new_y);
                    if (ok and try self.repairFullyAttempt(new_x, new_y, steps - 1, new_dir))
                        return true;
                    self.putNeighbors(new_x, new_y, neighbors);
                }
            }
            // restore
            self.put(new_x, new_y, tile);
            return false; // dead end
        }
        return self.repairFullyAttempt(new_x, new_y, steps - 1, new_dirs);
    }

    pub fn repairFully(self: *PCB) !void {
        while (self.repairMore()) {}
        // TODO: convert existing segments to "nets" that are fast to traverse
        const total_steps: usize = self.tiles.len - self.countObstructions();
        const ok = try self.repairFullyAttempt(0, 0, total_steps, Dir.right);
        if (!ok) return error.CouldNotRepair;
    }
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buf: [38]u8 = undefined;
    var outw = Io.File.stdout().writer(io, &stdout_buf);
    const stdout = &outw.interface;
    defer stdout.flush() catch {};

    //const allocator = init.gpa;
    const allocator = init.arena.allocator();

    var read_buf: [4096]u8 = undefined;
    var file = try std.Io.Dir.cwd().openFile(io, "input.txt", .{ .mode = .read_only });
    defer file.close(io);
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;

    var pcb: PCB = .empty;
    defer pcb.deinit(allocator);

    var y: usize = 0;
    while (try reader.takeDelimiter('\n')) |line| : (y += 1) {
        try pcb.parseLine(allocator, y, line);
    }

    pcb.repairPartially();
    const result1 = pcb.printTime();
    try stdout.print("Part1: {d}\n", .{result1});

    try pcb.repairFully();
    const result2 = pcb.printTime();
    try stdout.print("Part2: {d}\n", .{result2});
}

test "3x3 sample" {
    const allocator = std.testing.allocator;
    const input = .{
        "F-7",
        "|#|",
        "L-J",
    };
    var pcb: PCB = .empty;
    defer pcb.deinit(allocator);
    inline for (input, 0..) |line, y| {
        try pcb.parseLine(allocator, y, line);
    }
    try std.testing.expectEqual(50104, pcb.printTime());
    try pcb.repairFully(); // check that it's detected as solved
}

const smaller_sample_input = .{
    "...#..",
    "......",
    "F...F.",
    "L..7..",
    "......",
    "...#..",
};

test "small sample partial repair" {
    const allocator = std.testing.allocator;
    const input = smaller_sample_input;
    var pcb: PCB = .empty;
    defer pcb.deinit(allocator);
    inline for (input, 0..) |line, y| {
        try pcb.parseLine(allocator, y, line);
    }
    pcb.repairPartially();
    try std.testing.expectEqual(290521, pcb.printTime());

}

test "small sample full repair" {
    const allocator = std.testing.allocator;
    const input = smaller_sample_input;
    var pcb: PCB = .empty;
    defer pcb.deinit(allocator);
    inline for (input, 0..) |line, y| {
        try pcb.parseLine(allocator, y, line);
    }
    pcb.repairPartially();
    try pcb.repairFully();
    try std.testing.expectEqual(662985, pcb.printTime());
}

const larger_sample_input = .{
    "..........",
    ".|.F..|...",
    "..|....-..",
    "...L.F-..J",
    "L...#...-.",
    ".....-...|",
    "..7#L..|..",
    "|.........",
    "..||..-.-.",
    "..........",
};

test "larger sample partial repair" {
    const allocator = std.testing.allocator;
    const input = larger_sample_input;
    var pcb: PCB = .empty;
    defer pcb.deinit(allocator);
    inline for (input, 0..) |line, y| {
        try pcb.parseLine(allocator, y, line);
    }
    pcb.repairPartially();
    try std.testing.expectEqual(1853455, pcb.printTime());
}

test "larger sample full repair" {
    const allocator = std.testing.allocator;
    const input = larger_sample_input;
    var pcb: PCB = .empty;
    defer pcb.deinit(allocator);
    inline for (input, 0..) |line, y| {
        try pcb.parseLine(allocator, y, line);
    }
    pcb.repairPartially();
    try pcb.repairFully();
    try std.testing.expectEqual(2663193, pcb.printTime());
}
