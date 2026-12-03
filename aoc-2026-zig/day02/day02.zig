const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const waypoints: [6]u8 = .{ 'r', 'o', 'y', 'g', 'b', 'v' };

fn getDistance(allocator: Allocator, program: []const u8) !usize {
    // NOTE: instead of creating a map of maps, we could've assigned integer values to the program
    var map: std.AutoHashMap(u8, std.AutoHashMap(u8, u8)) = .init(allocator);
    try map.ensureTotalCapacity(waypoints.len);
    defer map.deinit();
    defer {
        var it = map.iterator();
        while (it.next()) |item| {
            item.value_ptr.deinit();
        }
    }
    for (0..waypoints.len) |i| {
        const from = waypoints[i];
        const entry = map.getOrPutAssumeCapacity(from);
        std.debug.assert(!entry.found_existing);
        entry.value_ptr.* = .init(allocator);
        try entry.value_ptr.ensureTotalCapacity(waypoints.len);
        for (0..waypoints.len) |j| {
            const to = waypoints[j];
            const dist = if (j > i) (j - i) else (j + waypoints.len - i);
            entry.value_ptr.*.putAssumeCapacity(to, @intCast(dist));
        }
    }

    var res: usize = 0;
    var from: u8 = 'r';
    for (program) |to| {
        var moves = map.get(from) orelse return error.BadWaypoint;
        res += moves.get(to).?;
        from = to;
    }
    return res;
}

fn getMaxDistance(allocator: Allocator, program: []const u8) !usize {
    var counts: std.AutoHashMap(u8, usize) = .init(allocator);
    defer counts.deinit();
    try counts.ensureTotalCapacity(waypoints.len);

    for (waypoints) |to| {
        try counts.put(to, 0);
    }
    for (program) |to| {
        const value_ptr = counts.getPtr(to) orelse return error.BadWaypoint;
        value_ptr.* += 1;
    }

    // NOTE: we could've duplicated the string and walked backwards to find the next best instead of creating a map
    var best_distance: std.AutoHashMap(u8, [waypoints.len]u8) = .init(allocator);
    defer best_distance.deinit();
    for (waypoints, 0..) |c, i| {
        var values: [waypoints.len]u8 = undefined;
        for (0..waypoints.len) |j| {
            values[j] = waypoints[(waypoints.len + i - j) % waypoints.len];
        }
        try best_distance.put(c, values);
    }

    var res: usize = 0;
    var from: u8 = 'r';
    while (true) {
        const best = best_distance.get(from).?;
        for (best, 0..) |to, i| {
            const entry = counts.getEntry(to) orelse unreachable;
            if (entry.value_ptr.* != 0) {
                const dist = best.len - i;
                res += dist + best.len * (entry.value_ptr.* - 1);
                entry.value_ptr.* = 0;
                from = to;
                break;
            }
            if (i == best.len - 1) return res;
        }
    }
    unreachable;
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
    var program = try reader.allocRemaining(allocator, .unlimited);
    defer allocator.free(program);
    const end = std.mem.lastIndexOfNone(u8, program, &.{ '\n', '\r' });
    program.len = if (end) |p| p + 1 else 0;

    const result1 = try getDistance(allocator, program);
    try stdout.print("Part1: {d}\n", .{result1});
    const result2 = try getMaxDistance(allocator, program);
    try stdout.print("Part2: {d}\n", .{result2});
}

test "part1Sample1" {
    const program: []const u8 = "obbvb";
    try std.testing.expectEqual(16, try getDistance(std.testing.allocator, program));
}

test "part1Sample2" {
    const program: []const u8 = "roygbv";
    try std.testing.expectEqual(11, try getDistance(std.testing.allocator, program));
}

test "part1Sample3" {
    const program: []const u8 = "vbgyor";
    try std.testing.expectEqual(30, try getDistance(std.testing.allocator, program));
}

test "part1Sample4" {
    const program: []const u8 = "vvvvvv";
    try std.testing.expectEqual(35, try getDistance(std.testing.allocator, program));
}

test "part2Sample1" {
    const program: []const u8 = "rybryb";
    try std.testing.expectEqual(32, try getMaxDistance(std.testing.allocator, program));
}

test "part2Sample2" {
    const program: []const u8 = "vrvbvg";
    try std.testing.expectEqual(33, try getMaxDistance(std.testing.allocator, program));
}

test "part2Sample3" {
    const program: []const u8 = "groovyyoyo";
    try std.testing.expectEqual(55, try getMaxDistance(std.testing.allocator, program));
}

test "part2Sample4" {
    const program: []const u8 = "roygbvroygbvroygbv";
    try std.testing.expectEqual(103, try getMaxDistance(std.testing.allocator, program));
}
