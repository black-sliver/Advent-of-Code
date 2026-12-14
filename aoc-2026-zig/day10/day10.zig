const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const Tile = enum {
    wall,
    path,
    robot,
    shelter,
};

const Region = struct {
    tiles: std.ArrayList(Tile),
    width: u8,

    pub const empty: Region = .{ .tiles = .empty, .width = 0, };

    pub fn deinit(self: *Region, allocator: Allocator) void {
        self.tiles.deinit(allocator);
        self.width = 0;
    }

    pub fn addLine(self: *Region, allocator: Allocator, line: []const u8) !void {
        std.debug.assert(line.len > 0);
        if (self.width == 0) {
            if (line.len > 255) return error.LineTooLong;
            self.width = @intCast(line.len);
            try self.tiles.ensureTotalCapacity(allocator, 7 * self.width);
        } else if (self.width != line.len) {
            return error.BadInput;
        }
        for (line) |c| {
            try self.tiles.append(allocator, switch (c) {
                '#' => .wall,
                '.' => .path,
                '@' => .robot,
                'S' => .shelter,
                else => {
                    return error.BadInput;
                },
            });
        }
    }

    fn bfs(self: *const Region, allocator: Allocator, start: u16) !u32 {
        const Node = struct {
            pos: u16,
            dist: u32,
        };

        const tiles = self.tiles.items;

        var visited = try allocator.alloc(bool, self.tiles.items.len);
        defer allocator.free(visited);
        @memset(visited, false);
        visited[start] = true;

        var queue: std.Deque(Node) = try .initCapacity(allocator, 2);
        defer queue.deinit(allocator);
        queue.pushBackAssumeCapacity(.{ .pos = start, .dist = 0 });

        while (queue.popFront()) |node| {
            if (tiles[node.pos] == .shelter) return node.dist;
            const candidates = .{ node.pos - 1, node.pos + 1, node.pos - self.width, node.pos + self.width };
            inline for (candidates) |candidate| {
                if (tiles[candidate] != .wall and !visited[candidate]) {
                    visited[candidate] = true;
                    try queue.pushBack(allocator, .{ .pos = candidate, .dist = node.dist + 1 });
                }
            }
        }
        return error.NotSolved;
    }

    inline fn tryPos(self: *const Region, pos: u16, next: u16) u16 {
        return if (self.tiles.items[next] != .wall) next else pos;
    }

    fn tryLeft(self: *const Region, pos: u16) u16 {
        return self.tryPos(pos, pos - 1);
    }

    fn tryRight(self: *const Region, pos: u16) u16 {
        return self.tryPos(pos, pos + 1);
    }

    fn tryUp(self: *const Region, pos: u16) u16 {
        return self.tryPos(pos, pos - self.width);
    }

    fn tryDown(self: *const Region, pos: u16) u16 {
        return self.tryPos(pos, pos + self.width);
    }

    fn bfsAll(self: *const Region, allocator: Allocator, starts: []u16) !u32 {
        // NOTE: this is complete jank, but with -OReleaseFast it finishes in 90 seconds
        const Coords = [12]u16; // lol
        const Node = struct {
            pos: Coords,
            dist: u32,
        };

        const tiles = self.tiles.items;
        const count = starts.len;

        var start: Node = .{ .pos = @splat(0), .dist = 0 };
        if (starts.len > start.pos.len) return error.TooManyRobots;
        @memcpy(start.pos[0..count], starts);

        var visited: std.AutoHashMap(Coords, void) = .init(allocator);
        defer visited.deinit();
        try visited.put(start.pos, {});

        var queue: std.Deque(Node) = try .initCapacity(allocator, 2);
        defer queue.deinit(allocator);
        queue.pushBackAssumeCapacity(start);

        while (queue.popFront()) |node| {
            for (0..count) |i| {
                if (tiles[node.pos[i]] != .shelter) break;
                if (i == count - 1) return node.dist;
            }
            const dirs = .{ tryLeft, tryRight, tryUp, tryDown };
            inline for (dirs) |f| {
                var next: Node = node; // copy
                next.dist += 1;
                for (0..count) |i| {
                    next.pos[i] = f(self, next.pos[i]);
                }
                const e = try visited.getOrPut(next.pos);
                if (!e.found_existing) {
                    try queue.pushBack(allocator, next);
                }
            }
        }
        return error.NotSolved;
    }

    pub fn solveIndividual(self: *const Region, allocator: Allocator) !u32 {
        const inside_start = self.width + 1; // first row and first col is all walls
        const inside_end = self.tiles.items.len - self.width - 1; // last row and col is all walls
        const inside = self.tiles.items[inside_start..inside_end];
        const robot_count = std.mem.countScalar(Tile, inside, .robot);
        const shelter_count = std.mem.countScalar(Tile, inside, .shelter);
        std.debug.assert(shelter_count >= robot_count);
        std.debug.assert(robot_count > 0);

        const robots = try allocator.alloc(u16, robot_count);
        defer allocator.free(robots);
        var p: usize = inside_start - 1;
        for (robots) |*robot| {
            p = std.mem.indexOfScalarPos(Tile, self.tiles.items, p + 1, .robot) orelse unreachable;
            robot.* = @intCast(p);
        }

        var sum: u32 = 0;
        for (robots) |robot| {
            const one = try self.bfs(allocator, robot);
            sum += one;
        }
        return sum;
    }

    pub fn solveBroadcast(self: *const Region, allocator: Allocator) !u32 {
        const inside_start = self.width + 1; // first row and first col is all walls
        const inside_end = self.tiles.items.len - self.width - 1; // last row and col is all walls
        const inside = self.tiles.items[inside_start..inside_end];
        const robot_count = std.mem.countScalar(Tile, inside, .robot);
        const shelter_count = std.mem.countScalar(Tile, inside, .shelter);
        std.debug.assert(shelter_count >= robot_count);
        std.debug.assert(robot_count > 0);

        const robots = try allocator.alloc(u16, robot_count);
        defer allocator.free(robots);
        var p: usize = inside_start - 1;
        for (robots) |*robot| {
            p = std.mem.indexOfScalarPos(Tile, self.tiles.items, p + 1, .robot) orelse unreachable;
            robot.* = @intCast(p);
        }

        return try self.bfsAll(allocator, robots);
    }

    pub fn solveBroadcastInto(self: *const Region, allocator: Allocator, res: *u32) !void {
        res.* = try self.solveBroadcast(allocator);
        std.debug.print(".", .{});
    }
};

fn parseInput(allocator: Allocator, reader: *Io.Reader) ![]Region {
    var res: std.ArrayList(Region) = try .initCapacity(allocator, 3);
    defer res.deinit(allocator);
    var region: Region = .empty;

    while (try reader.takeDelimiter('\n')) |line| {
        if (line.len == 0) {
            try res.append(allocator, region);
            region = .empty;
        } else {
            try region.addLine(allocator, line);
        }
    }
    try res.append(allocator, region);
    return res.toOwnedSlice(allocator);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buf: [48]u8 = undefined;
    var outw = Io.File.stdout().writer(io, &stdout_buf);
    const stdout = &outw.interface;
    defer stdout.flush() catch {};

    const allocator = init.gpa;

    var read_buf: [4096]u8 = undefined;
    var file = try std.Io.Dir.cwd().openFile(io, "input.txt", .{ .mode = .read_only });
    defer file.close(io);
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;

    const regions = try parseInput(allocator, reader);
    defer {
        for (regions) |*region| region.deinit(allocator);
        allocator.free(regions);
    }
    std.debug.assert(regions.len == 5);

    var result1: u64 = 1;
    for (regions) |region| {
        result1 *= try region.solveIndividual(allocator);
    }
    try stdout.print("Part1: {d}\n", .{result1});
    try stdout.flush();

    var results2 = try allocator.alloc(u32, regions.len);
    defer allocator.free(results2);
    var threads = try allocator.alloc(std.Thread, regions.len);
    defer allocator.free(threads);

    for (regions, 0..) |*region, i| {
        threads[i] = try std.Thread.spawn(.{}, Region.solveBroadcastInto, .{
            region,
            allocator,
            &results2[i],
        });
    }

    var result2: u64 = 1;
    for (threads, 0..) |*thread, i| {
        thread.join();
        result2 *= results2[i];
    }
    std.debug.print("\n", .{});
    try stdout.print("Part2: {d}\n", .{result2});
}

test "sample" {
    const allocator = std.testing.allocator;
    const sample =
        \\###################
        \\#@#...#@....#@....#
        \\#.#.#.#.###.#.#####
        \\#...#.#.#.#.#.#...#
        \\#.#####.#.#.#.#.#.#
        \\#....S#...#S#...#S#
        \\###################
        \\
        \\#########################
        \\#@..#.#@....#@..#.#@....#
        \\#.###.#.#####.#.#.#####.#
        \\#.....#.#...#.#.#.#.#...#
        \\#####.#.#.###.###.#.#.###
        \\#....S#....S#....S#....S#
        \\#########################
        \\
        \\#########################
        \\#@..#...#@....#.#@......#
        \\#.#.#.#.#.#####.#.#.#####
        \\#.#...#.#.#.....#.#.....#
        \\#.#######.#.###.#.#####.#
        \\#...#...#.#...#.#.#...#.#
        \\#.#.#.###.###.#.#.###.#.#
        \\#.#....S#.....#S#...#..S#
        \\#########################
        ;

    var reader = std.Io.Reader.fixed(sample);
    const regions = try parseInput(allocator, &reader);
    defer {
        for (regions) |*region| region.deinit(allocator);
        defer allocator.free(regions);
    }
    try std.testing.expectEqual(3, regions.len);
    try std.testing.expectEqual(28, try regions[0].solveIndividual(allocator));
    try std.testing.expectEqual(36, try regions[1].solveIndividual(allocator));
    try std.testing.expectEqual(48, try regions[2].solveIndividual(allocator));
    try std.testing.expectEqual(21, try regions[0].solveBroadcast(allocator));
    try std.testing.expectEqual(16, try regions[1].solveBroadcast(allocator));
    try std.testing.expectEqual(34, try regions[2].solveBroadcast(allocator));
}
