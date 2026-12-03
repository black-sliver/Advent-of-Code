const std = @import("std");
const Io = std.Io;

fn part1(tiles: []const u8, stride: usize) usize {
    std.debug.assert(tiles.len == stride * stride);
    var res: usize = 0;
    for (0..stride) |y1| {
        for (0..stride) |x1| {
            const corner1 = tiles[y1 * stride + x1];
            if (corner1 == 0)
                continue;
            for (x1+1..stride) |x2| {
                const y2 = y1 + x2 - x1;
                if (y2 >= stride)
                    break; // instead change the inner-most for loop?
                const corner2 = tiles[y1 * stride + x2];
                if (corner2 == 0)
                    continue;
                const corner3 = tiles[y2 * stride + x1];
                const corner4 = tiles[y2 * stride + x2];
                if (corner3 != 0 and corner4 != 0)
                    res += 1;
            }
        }
    }
    return res;
}

fn part2(tiles: []const u8, stride: usize) usize {
    std.debug.assert(tiles.len == stride * stride);
    var res: usize = 0;
    for (0..stride) |y1| {
        for (0..stride) |x1| {
            const corner1 = tiles[y1 * stride + x1];
            if (corner1 == 0)
                continue;
            for (y1..stride) |y2| {
                for (x1+1..stride) |x2| {
                    const corner2 = tiles[y2 * stride + x2];
                    if (corner2 == 0)
                        continue;
                    const dy12 = y2 - y1;
                    if (dy12 > x1)
                        continue;
                    const x3 = x1 - dy12;
                    const dx12 = x2 - x1;
                    const y3 = y1 + dx12;
                    if (y3 >= stride)
                        continue;
                    const corner3 = tiles[y3 * stride + x3];
                    if (corner3 == 0)
                        continue;
                    const dx23 = x2 - x3;
                    const y4 = y1 + dx23;
                    if (y4 >= stride)
                        continue;
                    const dx13 = x1 - x3;
                    const x4 = x2 - dx13;
                    const corner4 = tiles[y4 * stride + x4];
                    if (corner4 == 0)
                        continue;
                    res += 1;
                }
            }
        }
    }
    return res;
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
    var file = try std.Io.Dir.cwd().openFile(io, "input.txt", .{.mode = .read_only});
    defer file.close(io);
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;
    var first: bool = true;
    var stride: usize = 0;
    var tiles: []u8 = undefined;
    defer if (stride > 0) allocator.free(tiles);
    var y: usize = 0;
    while (try reader.takeDelimiter('\n')) |line| {
        if (first) {
            stride = line.len;
            if (stride == 0)
                break;
            tiles = try allocator.alloc(u8, stride * stride);
            first = false;
        } else if (line.len != stride) {
            return error.BadInput;
        }
        for (line, 0..) |c, x| {
            std.debug.assert(c == '#' or c == '.');
            tiles[y * stride + x] = if (c == '#') 1 else 0;
        }
        y += 1;
    }
    if (y != stride) {
        return error.BadInput; // not square
    }

    // 914698 too high
    const result1 = part1(tiles, stride);
    try stdout.print("Part1: {d}\n", .{result1});
    const result2 = part2(tiles, stride);
    try stdout.print("Part2: {d}\n", .{result2});
}

test "part1Sample1" {
    const tiles: []const u8 = &.{
        1, 0, 0, 0, 1, // #...#
        0, 0, 0, 0, 0, // .....
        0, 0, 0, 0, 0, // .....
        0, 0, 0, 0, 0, // .....
        1, 0, 0, 0, 1, // #...#
    };
    try std.testing.expectEqual(1, part1(tiles, 5));
}

test "part1Sample2" {
    const tiles: []const u8 = &.{
        0, 1, 0, 0, 1, // .#..#
        0, 0, 0, 0, 0, // .....
        0, 0, 0, 0, 0, // .....
        0, 1, 0, 0, 1, // .#..#
        0, 0, 0, 0, 0, // .....
    };
    try std.testing.expectEqual(1, part1(tiles, 5));
}

test "part1Sample3" {
    const tiles: []const u8 = &.{
        0, 0, 0, 0, 0, // .....
        0, 0, 0, 0, 0, // .....
        0, 1, 1, 0, 0, // .##..
        0, 1, 1, 0, 0, // .##..
        0, 0, 0, 0, 0, // .....
    };
    try std.testing.expectEqual(1, part1(tiles, 5));
}

test "part4Sample4" {
    const tiles: []const u8 = &.{
        1, 0, 1, 1, 1, // #.###
        0, 1, 1, 0, 1, // .##.#
        1, 1, 0, 1, 1, // ##.##
        0, 1, 0, 1, 0, // .#.#.
        0, 1, 1, 0, 1, // .##.#
    };
    try std.testing.expectEqual(1, part1(tiles, 5));
}

test "part1Sample5" {
    const tiles: []const u8 = &.{
        1, 0, 0, 1, // #..#
        0, 1, 1, 0, // .##.
        0, 1, 1, 0, // .##.
        1, 0, 0, 1, // #..#
    };
    try std.testing.expectEqual(2, part1(tiles, 4));
}

test "part1Sample6" {
    const tiles: []const u8 = &.{
        1, 0, 0, 0, 1, // #...#
        0, 0, 0, 0, 0, // .....
        0, 0, 1, 0, 1, // ..#.#
        0, 0, 0, 0, 0, // .....
        1, 0, 1, 0, 1, // #.#.#
    };
    try std.testing.expectEqual(2, part1(tiles, 5));
}

test "part1Sample7" {
    const tiles: []const u8 = &.{
        1, 0, 0, 0, 1, 0, 0, // #...#..
        0, 0, 0, 0, 0, 0, 0, // .......
        0, 0, 1, 0, 0, 0, 1, // ..#...#
        0, 0, 0, 0, 0, 0, 0, // .......
        1, 0, 0, 0, 1, 0, 0, // #...#..
        0, 0, 0, 0, 0, 0, 0, // .......
        0, 0, 1, 0, 0, 0, 1, // ..#...#
    };
    try std.testing.expectEqual(2, part1(tiles, 7));
}

test "part1Sample8" {
    const tiles: []const u8 = &.{
        0, 1, 1, 0, 0, // .##..
        0, 1, 1, 0, 1, // .##.#
        0, 0, 0, 0, 0, // .....
        1, 0, 1, 1, 0, // #.##.
        0, 0, 1, 1, 0, // ..##.
    };
    try std.testing.expectEqual(2, part1(tiles, 5));
}

test "part1Sample9" {
    const tiles: []const u8 = &.{
        1, 0, 1, 0, 1, // #.#.#
        0, 0, 0, 0, 0, // .....
        1, 0, 1, 0, 1, // #.#.#
        0, 0, 0, 0, 0, // .....
        1, 0, 1, 0, 1, // #.#.#
    };
    try std.testing.expectEqual(5, part1(tiles, 5));
}

test "part1Sample10" {
    const tiles: []const u8 = &.{
        1, 1, 1, 1, 1, // #####
        1, 1, 1, 1, 1, // #####
        1, 1, 1, 1, 1, // #####
        1, 1, 1, 1, 1, // #####
        1, 1, 1, 1, 1, // #####
    };
    try std.testing.expectEqual(30, part1(tiles, 5));
}

test "part2Sample1" {
    const tiles: []const u8 = &.{
        1, 0, 0, 0, 1, // #...#
        0, 0, 0, 0, 0, // .....
        0, 0, 0, 0, 0, // .....
        0, 0, 0, 0, 0, // .....
        1, 0, 0, 0, 1, // #...#
    };
    try std.testing.expectEqual(1, part2(tiles, 5));
}

test "part2Sample2" {
    const tiles: []const u8 = &.{
        0, 1, 0, 0, 0, // .#...
        0, 0, 0, 0, 1, // ....#
        0, 0, 0, 0, 0, // .....
        1, 0, 0, 0, 0, // #....
        0, 0, 0, 1, 0, // ...#.
    };
    try std.testing.expectEqual(1, part2(tiles, 5));
}

test "part2Sample3" {
    const tiles: []const u8 = &.{
        0, 0, 1, 0, 0, // ..#..
        0, 0, 0, 0, 0, // .....
        1, 0, 0, 0, 1, // #...#
        0, 0, 0, 0, 0, // .....
        0, 0, 1, 0, 0, // ..#..
    };
    try std.testing.expectEqual(1, part2(tiles, 5));
}

test "part2Sample6" {
    const tiles: []const u8 = &.{
        0, 0, 1, 0, 0, 0, 0, // ..#....
        0, 0, 0, 0, 1, 0, 0, // ....#..
        0, 1, 0, 0, 0, 0, 1, // .#....#
        0, 0, 0, 1, 0, 0, 0, // ...#...
        1, 0, 0, 0, 0, 1, 0, // #....#.
        0, 0, 1, 0, 0, 0, 0, // ..#....
        0, 0, 0, 0, 1, 0, 0, // ....#..
    };
    try std.testing.expectEqual(6, part2(tiles, 7));
}

test "part2Sample8" {
    const tiles: []const u8 = &.{
        1, 1, 1, 1, 1, 1, 1, // #######
        1, 1, 1, 1, 1, 1, 1, // #######
        1, 1, 1, 1, 1, 1, 1, // #######
        1, 1, 1, 1, 1, 1, 1, // #######
        1, 1, 1, 1, 1, 1, 1, // #######
        1, 1, 1, 1, 1, 1, 1, // #######
        1, 1, 1, 1, 1, 1, 1, // #######
    };
    try std.testing.expectEqual(196, part2(tiles, 7));
}
