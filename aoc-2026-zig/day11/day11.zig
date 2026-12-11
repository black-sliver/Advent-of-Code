const std = @import("std");
const Io = std.Io;

fn calculate(acc: i64, ins: []const u8) !i64 {
    var part_it = std.mem.splitSequence(u8, ins[6..], " if ");
    var action = part_it.first();
    var execute = true;
    if (part_it.next()) |condition| {
        const condition_val = try std.fmt.parseInt(i64, condition[6..], 10);
        if (condition[4] == '<') {
            execute = acc < condition_val;
        } else {
            execute = acc > condition_val;
        }
    }
    if (execute) {
        if (action[4] == '+') {
            return acc + try std.fmt.parseInt(i64, action[6..], 10);
        } else {
            const end = std.mem.findScalar(u8, action, ' ') orelse return error.InvalidAction;
            return try std.fmt.parseInt(i64, action[0..end], 10) - acc;
        }
    }
    return acc;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buf: [38]u8 = undefined;
    var outw = Io.File.stdout().writer(io, &stdout_buf);
    const stdout = &outw.interface;
    defer stdout.flush() catch {};

    //const allocator = init.gpa;
    //const allocator = init.arena.allocator();

    var read_buf: [4096]u8 = undefined;
    var file = try std.Io.Dir.cwd().openFile(io, "input.txt", .{ .mode = .read_only });
    defer file.close(io);
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;

    var acc: i64 = 2026;
    while (try reader.takeDelimiter('\n')) |line| {
        acc = try calculate(acc, line);
    }

    const result1 = acc;
    try stdout.print("Part1: {d}\n", .{result1});

    // const result2 = ...;
    // try stdout.print("Part2: {d}\n", .{result2});
}
