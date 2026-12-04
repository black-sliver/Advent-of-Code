const std = @import("std");
const Io = std.Io;

fn tryMatch(barcode: []const u8, len: usize) bool {
    for (0..len) |i| {
        var c = barcode[i];
        var n: usize = 1;
        while (i + n * len < barcode.len) : (n += 1) {
            const d = barcode[i + n * len];
            if (c == '?') {
                c = d;
            } else if (d != '?' and d != c) {
                return false;
            }
        }
    }
    return true;
}

fn getShortestInstructions(barcode: []const u8) usize {
    // NOTE: checking for all '?' or single-char does not make it faster
    if (barcode.len == 0) return 0;
    for (1..barcode.len) |len| {
        if (tryMatch(barcode, len)) return len;
    }
    return barcode.len;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buf: [36]u8 = undefined;
    var outw = Io.File.stdout().writer(io, &stdout_buf);
    const stdout = &outw.interface;
    defer stdout.flush() catch {};

    //const allocator = init.gpa;
    const allocator = init.arena.allocator();

    var map: std.AutoHashMap(u32, u32) = .init(allocator);
    defer map.deinit(); // could be skipped when using arena

    var read_buf: [1024]u8 = undefined;
    var file = try std.Io.Dir.cwd().openFile(io, "input.txt", .{ .mode = .read_only });
    defer file.close(io);
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;

    var result1: usize = 0;

    var part2_buffer: std.ArrayList(u8) = try .initCapacity(allocator, 23978);
    defer part2_buffer.deinit(allocator);
    while (try reader.takeDelimiter('\n')) |line| {
        result1 += getShortestInstructions(line);
        try part2_buffer.appendSlice(allocator, line);
    }

    try stdout.print("Part1: {d}\n", .{result1});
    const result2 = getShortestInstructions(part2_buffer.items);
    try stdout.print("Part2: {d}\n", .{result2});
}

test "part1Sample1" {
    try std.testing.expectEqual(true, tryMatch("rgbrgbrgbr", 3));
    try std.testing.expectEqual(3, getShortestInstructions("rgbrgbrgbr"));
}

test "part1Sample2" {
    try std.testing.expectEqual(2, getShortestInstructions("?rv"));
}

test "part1Sample3" {
    try std.testing.expectEqual(5, getShortestInstructions("o??v???y"));
}

test "part1Sample4" {
    try std.testing.expectEqual(4, getShortestInstructions("??bg?v??"));
}

test "part1Sample5" {
    try std.testing.expectEqual(1, getShortestInstructions("??b?????"));
}

test "part1Sample6" {
    try std.testing.expectEqual(1, getShortestInstructions("???"));
}

test "bad input" {
    try std.testing.expectEqual(0, getShortestInstructions(""));
}
