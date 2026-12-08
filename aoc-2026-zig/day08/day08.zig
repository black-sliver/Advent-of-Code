const std = @import("std");
const Io = std.Io;

fn getStep(p: usize) usize {
    // p is 0-based
    // step = floor((-1 + sqrt(1 + 8 * p)) / 2)
    const fp: f64 = @floatFromInt(p);
    const fr = (@sqrt(1 + 8 * fp) - 1) / 2 + 1;
    return @intFromFloat(fr);
}

fn getPrevLen(step: usize) usize {
    std.debug.assert(step >= 1);
    // n * (n + 1) / 2; n = step - 1
    return @divTrunc((step - 1) * step, 2); // or divExact
}

fn getChar(seed: []const u8, pos: usize) u8 {
    if (pos < seed.len)
        return seed[pos];
    const step = getStep(pos - seed.len);
    const step_out_start = seed.len + getPrevLen(step);
    const d = pos - step_out_start;
    const src_pos = (step - 1 + step - 1) - d;
    return getChar(seed, src_pos);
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

    var seed: ?[]u8 = null;
    defer if (seed != null) allocator.free(seed.?);
    var start: usize = 0;
    var len: usize = 0;

    while (try reader.takeDelimiter('\n')) |line| {
        var it = std.mem.splitSequence(u8, line, ": ");
        const name = it.next() orelse return error.InvalidLine;
        const val = it.next() orelse return error.NoValue;
        if (std.mem.find(u8, name, "length") != null) {
            len = try std.fmt.parseInt(usize, val, 10);
        } else if (std.mem.find(u8, name, "start") != null) {
            start = try std.fmt.parseInt(usize, val, 10);
        } else if (std.mem.eql(u8, name, "Seed")) {
            seed = try allocator.dupe(u8, val);
        } else {
            return error.UnknownLine;
        }
    }

    if (seed == null) return error.NoSeed;

    var result1 = try allocator.alloc(u8, len);
    defer allocator.free(result1);
    for (0..len) |i| result1[i] = getChar(seed.?, start - 1 + i);
    try stdout.print("Part1: {s}\n", .{result1});

    var result2 = try allocator.alloc(u8, len);
    defer allocator.free(result2);
    for (0..len) |i| result2[i] = getChar(seed.?, 100000000000000 + start - 1 + i);
    try stdout.print("Part2: {s}\n", .{result2});
}

test "prevLen" {
    try std.testing.expectEqual(3, getPrevLen(3));
}

test "step" {
    try std.testing.expectEqual(1, getStep(0));
    try std.testing.expectEqual(2, getStep(1));
    try std.testing.expectEqual(2, getStep(2));
    try std.testing.expectEqual(3, getStep(3));
    try std.testing.expectEqual(3, getStep(4));
    try std.testing.expectEqual(3, getStep(5));
    try std.testing.expectEqual(4, getStep(6));
    try std.testing.expectEqual(4, getStep(7));
    try std.testing.expectEqual(4, getStep(8));
    try std.testing.expectEqual(4, getStep(9));
    try std.testing.expectEqual(5, getStep(10));
}

test "simple" {
    const seed: []const u8 = "abcde";
    try std.testing.expectEqual('a', getChar(seed, 0));
    try std.testing.expectEqual('b', getChar(seed, 1));
    try std.testing.expectEqual('a', getChar(seed, 5));
    try std.testing.expectEqual('c', getChar(seed, 6));
    try std.testing.expectEqual('b', getChar(seed, 7));
    try std.testing.expectEqual('e', getChar(seed, 8));
    try std.testing.expectEqual('d', getChar(seed, 9));
    try std.testing.expectEqual('c', getChar(seed, 10));
}

test "sample" {
    const seed: []const u8 = "abcde";
    const start: usize = 60;
    // const len: usize = 8;
    const expected: []const u8 = "dceacbed";
    for (expected, 0..) |expected_char, i| {
        try std.testing.expectEqual(expected_char, getChar(seed, start + i - 1));
    }
}
