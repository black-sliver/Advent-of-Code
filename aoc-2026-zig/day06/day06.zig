const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const debug = false;

const IdSet = std.AutoHashMap(u32, void);
const NodeMap = std.AutoHashMap(u32, Node);
const Pos = [2]usize;

const Node = struct {
    id: u32,
    connection_count: u3 = 0,
    nodes: [4]u32 = .{ 0, 0, 0, 0 },

    pub fn addNode(self: *Node, other: *Node) !void {
        if (self.connection_count == 4) {
            return error.TooManyConnections;
        }
        for (0..self.connection_count) |i| {
            if (self.nodes[i] == other.id) {
                return error.DuplicateConnection;
            }
        }
        self.nodes[self.connection_count] = other.id;
        self.connection_count += 1;
    }

    pub fn isCorner(self: *Node) bool {
        return self.connection_count == 2;
    }

    pub fn isEdge(self: *Node) bool {
        return self.connection_count == 3;
    }

    pub fn walkEdge(self: *Node, nodes: *NodeMap, prev: *const Node) *Node {
        for (0..self.connection_count) |i| {
            var next = nodes.getPtr(self.nodes[i]) orelse continue;
            if (next != prev and (next.isEdge() or next.isCorner()))
                return next;
        }
        unreachable; // maybe it's not and we should return an error
    }

    pub fn findWithDistance(
        self: *const Node,
        distance: u32,
        nodes: *const NodeMap,
        result: *IdSet,
        visited: *std.AutoHashMap(u32, u32),
    ) !void {
        if (distance == 0) {
            if (!result.contains(self.id)) {
                try result.put(self.id, undefined);
            }
        } else {
            const e = try visited.getOrPut(self.id);
            if (e.found_existing and e.value_ptr.* >= distance) {
                return; // if we reached this node already with more remaining steps, this is not optimal
            }
            e.value_ptr.* = distance;
            for (0..self.connection_count) |i| {
                var node = nodes.getPtr(self.nodes[i]) orelse return error.BadData;
                if (node.isEdge()) continue; // small optimization
                try node.findWithDistance(distance - 1, nodes, result, visited);
            }
        }
    }

    pub fn findConnectedBut(self: *const Node, other_id: u32, not_id: u32, nodes: *const NodeMap) ?u32 {
        for (self.nodes[0..self.connection_count]) |node_id| {
            if (node_id == not_id) continue;
            var node = nodes.get(node_id) orelse unreachable;
            for (node.nodes[0..node.connection_count]) |connected_id| {
                if (connected_id == other_id)
                    return node_id;
            }
        }
        return null;
    }
};

fn parseLine(nodes: *NodeMap, line: []const u8) !void {
    const p_dash = std.mem.indexOfScalar(u8, line, '-') orelse return error.NoDash;
    const node1_id = try std.fmt.parseInt(u32, line[0..p_dash], 10);
    _ = try nodes.getOrPutValue(node1_id, .{ .id = node1_id });
    const remaining = line[p_dash + 1 ..];
    var it = std.mem.splitScalar(u8, remaining, ',');
    while (it.next()) |next| {
        const node2_id = try std.fmt.parseInt(u32, next, 10);
        const e2 = try nodes.getOrPut(node2_id);
        if (!e2.found_existing) {
            e2.value_ptr.* = .{ .id = node2_id };
        }
        const node1 = nodes.getPtr(node1_id) orelse unreachable;
        const node2 = e2.value_ptr;
        try node1.addNode(node2);
        try node2.addNode(node1);
    }
}

fn findCorner(nodes: *NodeMap) ?*Node {
    var it = nodes.valueIterator();
    while (it.next()) |node| {
        if (node.isCorner()) {
            return node;
        }
    }
    return null;
}

fn findCenter(allocator: Allocator, nodes: *NodeMap) !u32 {
    // 1---2---3
    // |   |
    // 4   x
    // |   |
    // 5---6---7

    const node_count = nodes.count();
    const width: u32 = std.math.sqrt(node_count);
    if (width * width != node_count) return error.NotSquare;
    // find any first corner 1
    const corner1 = findCorner(nodes) orelse return error.NoCorner;
    // walk along the edge from 1 to 3
    var steps_until_center = width / 2 - 1;
    var center12: *Node = undefined;
    var prev: *Node = corner1;
    var cur: *Node = nodes.getPtr(prev.nodes[0]) orelse unreachable;
    while (!cur.isCorner()) {
        if (steps_until_center == 0) {
            center12 = cur;
            steps_until_center = width; // don't trigger again
        } else {
            steps_until_center -= 1;
        }
        const next = cur.walkEdge(nodes, prev);
        prev = cur;
        cur = next;
    }
    const corner2 = cur;
    // walk along the edge from 1 to 5
    prev = corner1;
    cur = nodes.getPtr(prev.nodes[1]) orelse unreachable;
    while (!cur.isCorner()) {
        const next = cur.walkEdge(nodes, prev);
        prev = cur;
        cur = next;
    }
    const corner3 = cur;
    // walk along the edge from 5 to 7
    const cur0 = nodes.getPtr(cur.nodes[0]) orelse unreachable;
    cur = if (cur0 != prev) cur0 else nodes.getPtr(cur.nodes[1]) orelse unreachable;
    prev = corner3;
    steps_until_center = width / 2 - 1;
    var center34: *Node = undefined;
    while (!cur.isCorner()) {
        if (steps_until_center == 0) {
            center34 = cur;
            steps_until_center = width; // don't trigger again
        } else {
            steps_until_center -= 1;
        }
        const next = cur.walkEdge(nodes, prev);
        prev = cur;
        cur = next;
    }
    const corner4 = cur;
    if (debug) {
        std.debug.print("Corners:\n", .{});
        std.debug.print("  {any}\n", .{corner1});
        std.debug.print("  {any}\n", .{corner2});
        std.debug.print("  {any}\n", .{corner3});
        std.debug.print("  {any}\n", .{corner4});
        std.debug.print("Edge Centers:\n", .{});
        std.debug.print("  {any}\n", .{center12});
        std.debug.print("  {any}\n", .{center34});
    }
    // find all nodes exactly width / 2 away from center12 and center34
    var set1: IdSet = .init(allocator);
    defer set1.deinit();
    var set2: IdSet = .init(allocator);
    defer set2.deinit();
    var visited: std.AutoHashMap(u32, u32) = .init(allocator);
    defer visited.deinit();
    try center12.findWithDistance(width / 2, nodes, &set1, &visited);
    visited.clearRetainingCapacity();
    try center34.findWithDistance(width / 2, nodes, &set2, &visited);
    // overlap is the center of the grid
    var id_it = set1.keyIterator();
    while (id_it.next()) |key| {
        if (set2.contains(key.*)) {
            return key.*;
        }
    }
    return error.NoCenter;
}

fn nodesToGrid(allocator: Allocator, nodes: *NodeMap) ![]u32 {
    // NOTE: this is destructive. We sever connections while walking.
    const node_count = nodes.count();
    const width: u32 = std.math.sqrt(node_count);
    if (width * width != node_count) return error.NotSquare;
    var res = try allocator.alloc(u32, node_count);
    {
        // find any first corner
        const corner1 = findCorner(nodes) orelse return error.NoCorner;
        // walk along one edge and say it's +X
        var prev: *Node = corner1;
        var cur: *Node = nodes.getPtr(prev.nodes[0]) orelse unreachable;
        var y: usize = 0;
        var x: usize = 0;
        res[y * width + x] = corner1.id;
        x += 1;
        while (!cur.isCorner()) {
            res[y * width + x] = cur.id;
            x += 1;
            const next = cur.walkEdge(nodes, prev);
            prev = cur;
            cur = next;
        }
        res[y * width + x] = cur.id;
        // walk along the other edge and say it's +Y
        prev = corner1;
        cur = nodes.getPtr(prev.nodes[1]) orelse unreachable;
        y = 1;
        x = 0;
        while (!cur.isCorner()) {
            res[y * width + x] = cur.id;
            y += 1;
            const next = cur.walkEdge(nodes, prev);
            prev = cur;
            cur = next;
        }
        res[y * width + x] = cur.id;
    }
    // fill in the rest
    for (1..width) |y| {
        for (1..width) |x| {
            const top_left_id = res[(y - 1) * width + (x - 1)];
            const left_id = res[y * width + (x - 1)];
            const top_id = res[(y - 1) * width + x];
            var top_node = nodes.getPtr(top_id) orelse unreachable;
            const this_id = top_node.findConnectedBut(left_id, top_left_id, nodes) orelse unreachable;
            res[y * width + x] = this_id;
        }
    }
    return res;
}

fn mirrorX(p: *Pos, width: usize) void {
    p[0] = width - 1 - p[0];
}

fn mirrorY(p: *Pos, width: usize) void {
    p[1] = width - 1 - p[1];
}

fn rotate(p: *Pos, width: usize) void {
    const new_x = p[1];
    p[1] = width - 1 - p[0];
    p[0] = new_x;
}

fn move(p: *Pos, d: [2]isize) void {
    const x: isize = @intCast(p[0]);
    const y: isize = @intCast(p[1]);
    p[0] = @intCast(x + d[0]);
    p[1] = @intCast(y + d[1]);
}

fn findPosition(grid: []const u32, needle: u32) !Pos {
    const width: u32 = std.math.sqrt(grid.len);
    // first find the untransformed coords of 1, 2, 3 and needle (this could've been done while filling the grid)
    var p1: Pos = .{ 0, 0 }; // 47,30
    var p2: Pos = .{ 0, 0 }; // 29,59
    var p3: Pos = .{ 0, 0 }; // 56,35
    var pn: Pos = .{ 0, 0 }; // result
    for (0..width) |y| {
        for (0..width) |x| {
            const id = grid[y * width + x];
            if (id == 1) {
                p1 = .{ x, y };
            } else if (id == 2) {
                p2 = .{ x, y };
            } else if (id == 3) {
                p3 = .{ x, y };
            } else if (id == needle) {
                pn = .{ x, y };
            }
        }
    }
    // rotate and flip such that
    // x3 > x1 > x2 and y2 > y3 > y1
    for (0..4) |_| {
        const xok = p3[0] > p1[0] and p1[0] > p2[0];
        const yok = p2[1] > p3[1] and p3[1] > p1[1];
        if (xok) {
            if (yok) break;
            if (p2[1] < p3[1] and p3[1] < p1[1]) { // flipped
                mirrorY(&p1, width);
                mirrorY(&p2, width);
                mirrorY(&p3, width);
                mirrorY(&pn, width);
                break;
            }
        }
        if (yok) {
            if (p3[0] < p1[0] and p1[0] < p2[0]) { // flipped
                mirrorX(&p1, width);
                mirrorX(&p2, width);
                mirrorX(&p3, width);
                mirrorX(&pn, width);
            }
            break;
        }
        rotate(&p1, width);
        rotate(&p2, width);
        rotate(&p3, width);
        rotate(&pn, width);
    }
    if (!(p3[0] > p1[0] and p1[0] > p2[0] and p2[1] > p3[1] and p3[1] > p1[1])) {
        return error.BadCoords;
    }
    // now x1,y1 needs to be moved to 47,30
    const x1: isize = @intCast(p1[0]);
    const y1: isize = @intCast(p1[1]);
    const d: [2]isize = .{ 47 - x1, 30 - y1 };
    move(&p1, d);
    // we can verify the transformation by checking x2,y2 and x3,y3
    move(&p2, d);
    move(&p3, d);
    if (p2[0] != 29 or p2[1] != 59 or p3[0] != 56 or p3[1] != 35) {
        return error.BadCoords;
    }
    move(&pn, d);
    return pn;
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

    var nodes: NodeMap = .init(allocator);

    while (try reader.takeDelimiter('\n')) |line| {
        try parseLine(&nodes, line);
    }

    if (debug) {
        var num_corners: usize = 0;
        var num_edges: usize = 0;
        var num_rest: usize = 0;
        var it = nodes.valueIterator();
        while (it.next()) |node| {
            std.debug.assert(node.connection_count > 1);
            if (node.isCorner()) {
                num_corners += 1;
            } else if (node.isEdge()) {
                num_edges += 1;
            } else {
                num_rest += 1;
            }
        }
        std.debug.print("corners: {d}\n", .{num_corners});
        std.debug.print("edges:   {d}\n", .{num_edges});
        std.debug.print("rest:    {d}\n", .{num_rest});
    }

    const result1 = try findCenter(allocator, &nodes);
    try stdout.print("Part1: {d}\n", .{result1});
    const grid = try nodesToGrid(allocator, &nodes);
    defer allocator.free(grid);
    const pos = try findPosition(grid, 2026);
    try stdout.print("Part2: {d},{d}\n", .{ pos[0], pos[1] });
}

fn printGrid(grid: []const u32) void {
    const width: u32 = std.math.sqrt(grid.len);
    for (0..width) |y| {
        std.debug.print("{d:4}", .{grid[y * width]});
        for (1..width) |x| {
            std.debug.print(" {d:4}", .{grid[y * width + x]});
        }
        std.debug.print("\n", .{});
    }
    std.debug.print("\n", .{});
}

test "sample" {
    const allocator = std.testing.allocator;
    const input = .{
        "7-8",
        "6-9,8",
        "1-4,6",
        "5-7,6,2",
        "9-2,4",
        "3-1",
        "8-3",
    };
    var nodes: NodeMap = .init(allocator);
    defer nodes.deinit();
    inline for (input) |line| {
        try parseLine(&nodes, line);
    }
    try std.testing.expectEqual(6, try findCenter(allocator, &nodes));
    const res = try nodesToGrid(allocator, &nodes);
    // printGrid(res);
    // check that all numbers are unique
    for (res, 0..) |a, i| {
        for (res[i + 1 ..]) |b| {
            try std.testing.expect(a != b);
        }
    }
    defer allocator.free(res);
}

test "5x5" {
    //  1  2  3  4  5
    //  6  7  8  9 10
    // 11 12 13 14 15
    // 16 17 18 19 20
    // 21 22 23 24 25
    const allocator = std.testing.allocator;
    const input = .{
        "1-2,6",
        "2-3,7",
        "3-4,8",
        "4-5,9",
        "5-10",
        "6-7,11",
        "7-8,12",
        "8-9,13",
        "9-10,14",
        "10-15",
        "11-12,16",
        "12-13,17",
        "13-14,18",
        "14-15,19",
        "15-20",
        "16-17,21",
        "17-18,22",
        "18-19,23",
        "19-20,24",
        "20-25",
        "21-22",
        "22-23",
        "23-24",
        "24-25",
    };
    var nodes: NodeMap = .init(allocator);
    defer nodes.deinit();
    inline for (input) |line| {
        try parseLine(&nodes, line);
    }
    try std.testing.expectEqual(13, try findCenter(allocator, &nodes));
    const res = try nodesToGrid(allocator, &nodes);
    // printGrid(res);
    // check that all numbers are unique
    for (res, 0..) |a, i| {
        for (res[i + 1 ..]) |b| {
            try std.testing.expect(a != b);
        }
    }
    defer allocator.free(res);
}
