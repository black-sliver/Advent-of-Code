const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const Op = enum {
    Set,
    Div,
    Mul,
    Oct,
    Replace,
    Bksp,
};

const Button = struct {
    // TODO: tagged union
    op: Op,
    val1: u8 = 0, // char for Set and Replace, number for Div and Mul
    val2: u8 = 0, // char for Replace, unused
};

fn parseButtons(allocator: Allocator, input: []const u8) !std.ArrayList(Button)
{
    // this can be written a lot nicer
    var res: std.ArrayList(Button) = .empty;
    errdefer res.deinit(allocator);
    var p1 = std.mem.indexOfScalar(u8, input, '[');
    while (p1 != null) {
        const p2 = std.mem.indexOfScalarPos(u8, input, p1.? + 1,']') orelse return error.MissingClose;
        const one = input[p1.? + 1..p2];
        if (one.len == 1) {
            try res.append(allocator, .{
                .op = .Set,
                .val1 = one[0],
            });
        } else if (one.len == 2 and one[0] == '*') {
            try res.append(allocator, .{
                .op = .Mul,
                .val1 = try std.fmt.parseInt(u8, one[1..], 10),
            });
        } else if (one.len == 2 and one[0] == '/') {
            try res.append(allocator, .{
                .op = .Div,
                .val1 = try std.fmt.parseInt(u8, one[1..], 10),
            });
        } else if (one.len == 4 and one[1] == '-' and one[2] == '>') {
            try res.append(allocator, .{
                .op = .Replace,
                .val1 = one[0],
                .val2 = one[3],
            });
        } else if (one.len == 3 and one[0] == 'o') {
            try res.append(allocator, .{
                .op = .Oct,
            });
        } else if (one.len == 4 and one[0] == 'b') {
            try res.append(allocator, .{
                .op = .Bksp,
            });
        } else {
            return error.InvalidButton;
        }
        p1 = std.mem.indexOfScalarPos(u8, input, p2 + 1,'[');
    }
    return res;
}

fn press(num: [4]u8, btn: Button) ![4]u8 {
    var res = num;
    switch (btn.op) {
        .Set => {
            res[0] = res[1];
            res[1] = res[2];
            res[2] = res[3];
            res[3] = btn.val1;
        },
        .Mul => {
            var v = try std.fmt.parseInt(u32, &res, 10);
            v *= btn.val1;
            if (v <= 9999) {
                _ = std.fmt.printInt(&res, v, 10, .lower, .{ .fill = '0', .width = 4 });
            }
        },
        .Div => {
            var v = try std.fmt.parseInt(u16, &res, 10);
            v = @divFloor(v, btn.val1);
            _ = std.fmt.printInt(&res, v, 10, .lower, .{ .fill = '0', .width = 4 });
        },
        .Bksp => {
            res[3] = res[2];
            res[2] = res[1];
            res[1] = res[0];
            res[0] = '0';
        },
        .Oct => {
            const v = try std.fmt.parseInt(u16, &res, 10);
            if (v < 4096) {
                _ = std.fmt.printInt(&res, v, 8, .lower, .{ .fill = '0', .width = 4 });
            }
        },
        .Replace => {
            if (btn.val1 == '0') {
                // special handling :(
                if (res[0] == '0') {
                    res[0] = 0;
                    if (res[1] == '0') {
                        res[1] = 0;
                        if (res[2] == '0') {
                            res[2] = 0;
                        }
                    }
                }
            }
            std.mem.replaceScalar(u8, &res, btn.val1, btn.val2);
            std.mem.replaceScalar(u8, &res, 0, '0');
        }
    }
    return res;
}

fn part1(allocator: Allocator, buttons: []const Button) !usize {
    const zero: [4]u8 = .{ '0', '0', '0', '0' };

    var numbers: std.AutoHashMap([4]u8, void) = .init(allocator);
    defer numbers.deinit();
    try numbers.put(zero, undefined);

    var res: usize = 0;
    for (buttons) |btn1| {
        const num1 = try press(zero, btn1);
        const e1 = try numbers.getOrPut(num1);
        if (!e1.found_existing) res += try std.fmt.parseInt(usize, &num1, 10);
        for (buttons) |btn2| {
            const num2 = try press(num1, btn2);
            const e2 = try numbers.getOrPut(num2);
            if (!e2.found_existing) res += try std.fmt.parseInt(usize, &num2, 10);
            for (buttons) |btn3| {
                const num3 = try press(num2, btn3);
                const e3 = try numbers.getOrPut(num3);
                if (!e3.found_existing) res += try std.fmt.parseInt(usize, &num3, 10);
            }
        }
    }
    return res;
}

fn part2(allocator: Allocator, buttons: []const Button) !usize {
    const zero: [4]u8 = .{'0', '0', '0', '0'};

    var numbers_set: std.AutoHashMap([4]u8, void) = .init(allocator);
    defer numbers_set.deinit();
    try numbers_set.put(zero, undefined);

    var new_numbers: std.ArrayList([4]u8) = try .initCapacity(allocator, buttons.len + 1);
    defer new_numbers.deinit(allocator);
    new_numbers.appendAssumeCapacity(zero);

    var res: usize = 0;
    while (new_numbers.pop()) |num| {
        for (buttons) |btn| {
            const new_num = try press(num, btn);
            if (!numbers_set.contains(new_num)) {
                try numbers_set.put(new_num, undefined);
                res += try std.fmt.parseInt(usize, &new_num, 10);
                try new_numbers.append(allocator, new_num);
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

    var read_buf: [1024]u8 = undefined;
    var file = try std.Io.Dir.cwd().openFile(io, "input.txt", .{ .mode = .read_only });
    defer file.close(io);
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;
    const input = try reader.allocRemaining(allocator, .unlimited);
    defer allocator.free(input);

    var buttons = try parseButtons(allocator, input);
    defer buttons.deinit(allocator);
    const result1 = try part1(allocator, buttons.items);
    try stdout.print("Part1: {d}\n", .{result1});
    const result2 = try part2(allocator, buttons.items);
    try stdout.print("Part2: {d}\n", .{result2});
}

test "test1" {
    var buttons = try parseButtons(std.testing.allocator, "[9] [*9] [/2] [1->9] [oct] [bksp]");
    defer buttons.deinit(std.testing.allocator);
    const result = try part1(std.testing.allocator, buttons.items);
    try std.testing.expectEqual(4268, result);
}

test "test2" {
    var buttons = try parseButtons(std.testing.allocator, "[9] [*9] [/2] [1->9] [oct] [bksp]");
    defer buttons.deinit(std.testing.allocator);
    const result = try part2(std.testing.allocator, buttons.items);
    try std.testing.expectEqual(35332647, result);
}
