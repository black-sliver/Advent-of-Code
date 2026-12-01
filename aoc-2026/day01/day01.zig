const std = @import("std");
const Io = std.Io;

const Pair = struct {
    id: u32,
    count: usize,
};

fn sortByCountDesc(_: void, pair1: Pair, pair2: Pair) bool {
    return pair1.count > pair2.count;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var outw = Io.File.stdout().writer(io, &.{});
    const stdout = &outw.interface;
    defer stdout.flush() catch {};

    const allocator = init.gpa;

    var map: std.AutoHashMap(u32, usize) = .init(allocator);
    defer map.deinit();

    var read_buf: [1024]u8 = undefined;
    var file = try std.Io.Dir.cwd().openFile(io, "input.txt", .{.mode = .read_only});
    defer file.close(io);
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;
    while (try reader.takeDelimiter('\n')) |line| {
        const val = try std.fmt.parseInt(u32, line, 10);
        const entry = try map.getOrPutValue(val, 0);
        entry.value_ptr.* += 1;
    }

    var list: std.ArrayList(Pair) = try .initCapacity(allocator, map.count());
    defer list.deinit(allocator);
    var it = map.iterator();
    while (it.next()) |entry| {
        list.appendAssumeCapacity(.{ .id = entry.key_ptr.*, .count = entry.value_ptr.* });
    }
    std.mem.sortUnstable(Pair, list.items, {}, sortByCountDesc);

    const result1 = list.items[0].id * list.items[1].id * list.items[2].id;
    try stdout.print("Part1: {d}\n", .{result1});
    const n = list.items.len;
    const result2 = list.items[n - 1].id * list.items[n - 2].id * list.items[n - 3].id;
    try stdout.print("Part2: {d}\n", .{result2});
}
