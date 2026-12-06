const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const Replace = struct {
    from: u8,
    to: u8,
};

const Op = enum {
    set,
    div,
    mul,
    oct,
    replaceFrom0,
    replace,
    bksp,
};

const Button = union(Op) {
    set: u8,
    div: u8,
    mul: u8,
    oct: void,
    replaceFrom0: u8, // 0-> needs special handling :(
    replace: Replace,
    bksp: void,

    pub fn fromString(s: []const u8) !Button {
        if (s.len == 1) {
            return .{ .set = s[0] };
        }
        if (s.len == 2 and s[0] == '*') {
            return .{ .mul = try std.fmt.parseInt(u8, s[1..], 10) };
        }
        if (s.len == 2 and s[0] == '/') {
            return .{ .div = try std.fmt.parseInt(u8, s[1..], 10) };
        }
        if (s.len == 4 and s[1] == '-' and s[2] == '>') {
            if (s[0] == '0') {
                return .{ .replaceFrom0 = s[3] };
            } else {
                return .{ .replace = .{ .from = s[0], .to = s[3] } };
            }
        }
        if (s.len == 3 and s[0] == 'o') {
            return .{ .oct = undefined };
        }
        if (s.len == 4 and s[0] == 'b') {
            return .{ .bksp = undefined };
        }
        return error.InvalidButton;
    }

    pub fn press(self: Button, num: [4]u8) ![4]u8 {
        var res = num;
        switch (self) {
            .set => |char| {
                std.mem.copyForwards(u8, &res, res[1..]);
                res[res.len - 1] = char;
            },
            .mul => |val| {
                var v = try std.fmt.parseInt(u32, &res, 10);
                v *= val;
                if (v <= 9999) {
                    _ = std.fmt.printInt(&res, v, 10, .lower, .{ .fill = '0', .width = 4 });
                }
            },
            .div => |val| {
                var v = try std.fmt.parseInt(u32, &res, 10);
                v = @divFloor(v, val);
                _ = std.fmt.printInt(&res, v, 10, .lower, .{ .fill = '0', .width = 4 });
            },
            .bksp => {
                std.mem.copyBackwards(u8, res[1..], res[0 .. res.len - 1]);
                res[0] = '0';
            },
            .oct => {
                const v = try std.fmt.parseInt(u32, &res, 10);
                if (v < 4096) {
                    _ = std.fmt.printInt(&res, v, 8, .lower, .{ .fill = '0', .width = 4 });
                }
            },
            .replaceFrom0 => |to| { // special handling :(
                if (res[0] == '0') {
                    res[0] = 0;
                    if (res[1] == '0') {
                        res[1] = 0;
                        if (res[2] == '0') {
                            res[2] = 0;
                        }
                    }
                }
                std.mem.replaceScalar(u8, &res, '0', to);
                std.mem.replaceScalar(u8, &res, 0, '0');
            },
            .replace => |args| { // special handling :(
                std.mem.replaceScalar(u8, &res, args.from, args.to);
            },
        }
        return res;
    }
};

fn parseButtons(allocator: Allocator, input: []const u8) !std.ArrayList(Button) {
    var res: std.ArrayList(Button) = .empty;
    errdefer res.deinit(allocator);
    var next = std.mem.indexOfScalar(u8, input, '[');
    while (next) |p1| {
        const p2 = std.mem.indexOfScalarPos(u8, input, p1 + 1, ']') orelse return error.MissingClose;
        try res.append(allocator, try .fromString(input[p1 + 1 .. p2]));
        next = std.mem.indexOfScalarPos(u8, input, p2 + 1, '[');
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
        const num1 = try btn1.press(zero);
        const e1 = try numbers.getOrPut(num1);
        if (!e1.found_existing) res += try std.fmt.parseInt(usize, &num1, 10);
        for (buttons) |btn2| {
            const num2 = try btn2.press(num1);
            const e2 = try numbers.getOrPut(num2);
            if (!e2.found_existing) res += try std.fmt.parseInt(usize, &num2, 10);
            for (buttons) |btn3| {
                const num3 = try btn3.press(num2);
                const e3 = try numbers.getOrPut(num3);
                if (!e3.found_existing) res += try std.fmt.parseInt(usize, &num3, 10);
            }
        }
    }
    return res;
}

fn part2(allocator: Allocator, buttons: []const Button) !usize {
    const zero: [4]u8 = .{ '0', '0', '0', '0' };

    var numbers_set: std.AutoHashMap([4]u8, void) = .init(allocator);
    defer numbers_set.deinit();
    try numbers_set.put(zero, undefined);

    var new_numbers: std.ArrayList([4]u8) = try .initCapacity(allocator, buttons.len + 1);
    defer new_numbers.deinit(allocator);
    new_numbers.appendAssumeCapacity(zero);

    var res: usize = 0;
    while (new_numbers.pop()) |num| {
        for (buttons) |btn| {
            const new_num = try btn.press(num);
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
