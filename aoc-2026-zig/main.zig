// run/build with -lc -lz3 -fllvm
// i.e. `zig build-exe -OReleaseFast -lc -lz3 -fllvm main.zig`
// day09 breaks non-llvm-backend
const std = @import("std");
const Io = std.Io;

const days = [_]type{
    @import("day01/day01.zig"),
    @import("day02/day02.zig"),
    @import("day03/day03.zig"),
    @import("day04/day04.zig"),
    @import("day05/day05.zig"),
    @import("day06/day06.zig"),
    @import("day07/day07.zig"),
    @import("day08/day08.zig"),
    @import("day09/day09.zig"),
    // @import("day10/day10.zig"),
    // @import("day11/day11.zig"),
    // @import("day12/day12.zig"),
};

fn cdDay(io: Io, comptime day: usize) !void {
    const wd = std.fmt.comptimePrint("day{d:02}", .{day});
    var dir = try Io.Dir.cwd().openDir(io, wd, .{});
    defer dir.close(io);
    try std.process.setCurrentDir(io, dir);
}

fn cdParent(io: Io) !void {
    var dir = try Io.Dir.cwd().openDir(io, "..", .{});
    defer dir.close(io);
    try std.process.setCurrentDir(io, dir);
}

pub fn main(init: std.process.Init) !void {
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = Io.File.stdout().writer(init.io, &stdout_buffer);
    const stdout = &stdout_writer.interface;
    defer stdout.flush() catch {};

    var total_ms: f64 = 0;
    inline for (days, 1..) |day, number| {
        defer stdout.flush() catch {};

        try cdDay(init.io, number);
        defer cdParent(init.io) catch {};

        try stdout.print("Day {d:02}\n", .{number});
        try stdout.flush();

        const t1 = Io.Clock.now(.boot, init.io);
        var ok = true;
        day.main(init) catch {
            ok = false;
        };
        if (ok) {
            const t2 = Io.Clock.now(.boot, init.io);
            const elapsed = t1.durationTo(t2);
            const elapsed_ms = @as(f64, @floatFromInt(elapsed.toNanoseconds())) / std.time.ns_per_ms;
            total_ms += elapsed_ms;
            try stdout.print("took        {d:8.3} ms\n\n", .{elapsed_ms});
        } else {
            try stdout.print("FAILED - try `-fllvm -OReleaseSafe`\n\n", .{});
        }
    }
    try stdout.print("=======================\ntotal       {d:8.3} ms\n", .{total_ms});
}

test {
    std.testing.refAllDecls(@This());
}
