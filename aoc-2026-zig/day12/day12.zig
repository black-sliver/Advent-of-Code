const std = @import("std");
const mem = std.mem;
const Allocator = mem.Allocator;
const Io = std.Io;

const debug_recursive = false;
const debug_mundane = false;

const MundaneRoomMap = std.AutoHashMap(u8, MundaneRoom);
const RecursiveRoomMap = std.AutoHashMap(u8, RecursiveRoom);

const Dir = enum {
    left,
    right,
    up,
    down,
};

// NOTE: the final grid will be 19^8. log2(19^8) + 1 = 34 bits -> u64
const PathPoint = @Vector(2, u64);
const Path = struct {
    from_dir: Dir,
    to_dir: Dir,
    from: PathPoint,
    to: PathPoint,
    len: u64,
};

const PathOption = enum {
    horizontal,
    all,
};

const Edge = struct {
    to: usize, // index of node
    len: u64,
};

const RecursiveNode = struct {
    pos: PathPoint,
    dir: Dir, // left of, right of, above or below room at pos
    edge_count: u8,
    edge_buffer: [6]Edge, // NOTE: if we want to allow arbitrary inputs, this needs to be an ArrayList

    pub fn init(pos: PathPoint, dir: Dir) RecursiveNode {
        return .{ .pos = pos, .dir = dir, .edge_count = 0, .edge_buffer = @splat(.{ .to = 0, .len = 0 }) };
    }

    pub fn addEdge(self: *RecursiveNode, to: usize, len: u64) void {
        if (self.edge_count >= self.edge_buffer.len) @panic("Too many edges");
        std.debug.assert(self.edge_count < self.edge_buffer.len);
        self.edge_buffer[self.edge_count] = .{ .to = to, .len = len };
        self.edge_count += 1;
    }

    pub fn edges(self: *const RecursiveNode) []const Edge {
        return self.edge_buffer[0..self.edge_count];
    }
};

fn normalize(pos: PathPoint, dir: Dir) struct { PathPoint, Dir } {
    if (dir == Dir.left and pos[0] > 0) {
        return .{ .{ pos[0] - 1, pos[1] }, Dir.right };
    }
    if (dir == Dir.up and pos[1] > 0) {
        return .{ .{ pos[0], pos[1] - 1 }, Dir.down };
    }
    return .{ pos, dir };
}

fn findOrPutNode(allocator: Allocator, nodes: *std.ArrayList(RecursiveNode), pos: PathPoint, dir: Dir) !usize {
    for (nodes.items, 0..) |node, i| {
        if (@reduce(.And, node.pos == pos) and node.dir == dir)
            return i;
    }
    try nodes.append(allocator, .init(pos, dir));
    return nodes.items.len - 1;
}

const RecursiveRoom = struct {
    children: std.ArrayList(u8),
    width: usize,
    height: usize,
    paths: std.ArrayList(std.ArrayList(Path)),
    paths_done: std.ArrayList(bool),
    name: if (debug_recursive) u8 else void,

    pub const BuildError = error{
        OutOfMemory,
        RoomNotFound,
        Unexpected,
    };

    pub fn init(name: u8) RecursiveRoom {
        return .{
            .children = .empty,
            .width = 0,
            .height = 0,
            .paths = .empty,
            .paths_done = .empty,
            .name = if (debug_recursive) name else {},
        };
    }

    pub fn deinit(self: *RecursiveRoom, allocator: Allocator) void {
        self.children.deinit(allocator);
        self.width = 0;
        self.height = 0;
        for (self.paths.items) |*paths| paths.deinit(allocator);
        self.paths.deinit(allocator);
        self.paths_done.deinit(allocator);
    }

    pub fn appendRow(self: *RecursiveRoom, allocator: Allocator, line: []const u8) !void {
        if (line.len == 0) return error.EmptyLine;
        if (self.height == 0) {
            std.debug.assert(self.width == 0);
            if (@mod(line.len, 2) != 1) return error.WidthNotOdd;
            try self.children.ensureTotalCapacityPrecise(allocator, line.len * line.len);
            self.width = line.len;
        }
        if (line.len != self.width) return error.BadLine;
        self.children.appendSliceAssumeCapacity(line);
        self.height += 1;
    }

    fn findPaths0(
        self: *const RecursiveRoom,
        allocator: Allocator,
        start: usize,
        mundane_rooms: *const MundaneRoomMap,
    ) ![]u64 {
        // convert array of room names to array of room pointers
        const rooms = try allocator.alloc(*const MundaneRoom, self.children.items.len);
        defer allocator.free(rooms);
        for (self.children.items, 0..) |child, i| {
            rooms[i] = mundane_rooms.getPtr(child) orelse return error.RoomNotFound;
        }
        // the first (width + 1) * height nodes are left of and right of rooms
        // the second width * (height + 1) nodes are above and below of rooms
        const node_count = (self.width + 1) * self.height + (self.height + 1) * self.width;
        const horizontal_nodes = (self.width + 1) * self.height;
        std.debug.assert(start < node_count);
        const dist = try allocator.alloc(u64, node_count);
        errdefer allocator.free(dist);
        const infinity: u64 = std.math.maxInt(u64);
        @memset(dist, infinity);
        dist[start] = 0;
        // TODO: maybe use a priority queue instead of searching for min dist every time
        var queue: std.ArrayList(usize) = try .initCapacity(allocator, node_count);
        defer queue.deinit(allocator);
        for (try queue.addManyAsSliceBounded(node_count), 0..) |*el, i| {
            el.* = i;
        }
        while (queue.items.len > 0) {
            var min_i: usize = undefined;
            var min_dist = infinity;
            var queue_index: usize = 0;
            for (queue.items, 0..) |i, j| {
                if (dist[i] < min_dist) {
                    min_dist = dist[i];
                    min_i = i;
                    queue_index = j;
                }
            }
            if (min_dist == infinity) break; // remaining nodes are unreachable
            _ = queue.swapRemove(queue_index);
            if (min_i < horizontal_nodes) {
                const x = @mod(min_i, (self.width + 1));
                const y = @divTrunc(min_i, (self.width + 1));
                if (x > 0) {
                    const left_room = rooms[y * self.width + x - 1];
                    // connect to node left
                    if (left_room.getDistance(.right, .left)) |step| {
                        const j = min_i - 1;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) dist[j] = alt;
                    }
                    // connect to node left above
                    if (left_room.getDistance(.right, .up)) |step| {
                        const j = horizontal_nodes + y * self.width + x - 1;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) {
                            dist[j] = alt;
                        }
                    }
                    // connect to node left below
                    if (left_room.getDistance(.right, .down)) |step| {
                        const j = horizontal_nodes + (y + 1) * self.width + x - 1;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) {
                            dist[j] = alt;
                        }
                    }
                }
                if (x < self.width) {
                    const right_room = rooms[y * self.width + x];
                    // connect to node right
                    if (right_room.getDistance(.left, .right)) |step| {
                        const j = min_i + 1;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) {
                            dist[j] = alt;
                        }
                    }
                    // connect to node right above
                    if (right_room.getDistance(.left, .up)) |step| {
                        const j = horizontal_nodes + y * self.width + x;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) {
                            dist[j] = alt;
                        }
                    }
                    // connect to node right below
                    if (right_room.getDistance(.left, .down)) |step| {
                        const j = horizontal_nodes + (y + 1) * self.width + x;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) {
                            dist[j] = alt;
                        }
                    }
                }
            } else {
                const x = @mod(min_i - horizontal_nodes, self.width);
                const y = @divTrunc(min_i - horizontal_nodes, self.width);
                if (y > 0) {
                    const above_room = rooms[(y - 1) * self.width + x];
                    // connect to node above
                    if (above_room.getDistance(.down, .up)) |step| {
                        const j = horizontal_nodes + (y - 1) * self.width + x;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) dist[j] = alt;
                    }
                    // connect to node above left
                    if (above_room.getDistance(.down, .left)) |step| {
                        const j = (y - 1) * (self.width + 1) + x;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) dist[j] = alt;
                    }
                    // connect to node above right
                    if (above_room.getDistance(.down, .right)) |step| {
                        const j = (y - 1) * (self.width + 1) + x + 1;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) dist[j] = alt;
                    }
                }
                if (y < self.height) {
                    const below_room = rooms[y * self.width + x];
                    // connect to node below
                    if (below_room.getDistance(.up, .down)) |step| {
                        const j = horizontal_nodes + (y + 1) * self.width + x;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) dist[j] = alt;
                    }
                    // connect to node below left
                    if (below_room.getDistance(.up, .left)) |step| {
                        const j = y * (self.width + 1) + x;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) dist[j] = alt;
                    }
                    // connect to node below right
                    if (below_room.getDistance(.up, .right)) |step| {
                        const j = y * (self.width + 1) + x + 1;
                        const alt = min_dist + step + 1;
                        if (alt < dist[j]) dist[j] = alt;
                    }
                }
            }
        }
        return dist;
    }

    fn buildPaths0(
        self: *RecursiveRoom,
        allocator: Allocator,
        option: PathOption,
        mundane_rooms: *const MundaneRoomMap,
    ) BuildError!void {
        if (debug_mundane) {
            // assume mundane height = recursive height
            std.debug.print("{c}{d}:\n  ", .{ self.name, 0 });
            for (0..self.width) |x0| {
                for (0..self.width) |x1| {
                    if (x1 == @divTrunc(self.width, 2)) {
                        std.debug.print("{d}", .{x0});
                    } else {
                        std.debug.print(" ", .{});
                    }
                }
            }
            std.debug.print("\n", .{});
            for (0..self.height) |y0| {
                for (0..self.height) |y1| {
                    if (y1 == @divTrunc(self.height, 2)) {
                        std.debug.print("{d} ", .{y0});
                    } else {
                        std.debug.print("  ", .{});
                    }
                    for (0..self.width) |x0| {
                        const i = y0 * self.width + x0;
                        const room = mundane_rooms.get(self.children.items[i]) orelse return error.RoomNotFound;
                        const start = y1 * room.width;
                        std.debug.print("{s}", .{room.tiles[start .. start + room.width]});
                    }
                    std.debug.print("\n", .{});
                }
            }
        }
        const infinity: u64 = std.math.maxInt(u64);
        const level = 0;
        std.debug.assert(self.paths.items.len > level);
        const paths = &self.paths.items[level];
        // NOTE: since we don't know which connections we (have to) use, we find all -> Dijkstra from each start
        // dist will first have the horizontal nodes (left, right, so (width + 1) * height),
        // then vertical nodes (up, up, ..., down, so width * (height + 1)).
        const horizontal_nodes: usize = (self.width + 1) * self.height;
        // from all left to all right, all top, all bottom
        for (0..self.height) |y| {
            const x = 0;
            const i = y * (self.width + 1);
            const dists = try self.findPaths0(allocator, i, mundane_rooms);
            defer allocator.free(dists);
            for (0..self.height) |y_exit| {
                const j_right = y_exit * (self.width + 1) + self.width;
                if (dists[j_right] < infinity) {
                    try paths.append(allocator, .{
                        .from = .{ x, y },
                        .from_dir = Dir.left,
                        .to = .{ self.width - 1, y_exit },
                        .to_dir = Dir.right,
                        .len = dists[j_right],
                    });
                }
            }
            if (option == .horizontal) continue;
            for (0..self.width) |x_exit| {
                const y_top: usize = 0;
                const j_top = horizontal_nodes + y_top * self.width + x_exit;
                const y_bot: usize = self.height;
                const j_bot = horizontal_nodes + y_bot * self.width + x_exit;
                if (dists[j_top] < infinity) {
                    try paths.append(allocator, .{
                        .from = .{ x, y },
                        .from_dir = Dir.left,
                        .to = .{ x_exit, y_top },
                        .to_dir = Dir.up,
                        .len = dists[j_top],
                    });
                }
                if (dists[j_bot] < infinity) {
                    try paths.append(allocator, .{
                        .from = .{ x, y },
                        .from_dir = Dir.left,
                        .to = .{ x_exit, y_bot - 1 },
                        .to_dir = Dir.down,
                        .len = dists[j_bot],
                    });
                }
            }
        }
        if (option == .horizontal) return;
        // from all top to all right, all bottom
        for (0..self.width) |x| {
            const y = 0;
            const i = horizontal_nodes + x;
            const dists = try self.findPaths0(allocator, i, mundane_rooms);
            defer allocator.free(dists);
            for (0..self.height) |y_exit| {
                const j_right = y_exit * (self.width + 1) + self.width;
                if (dists[j_right] < infinity) {
                    try paths.append(allocator, .{
                        .from = .{ x, y },
                        .from_dir = Dir.up,
                        .to = .{ self.width - 1, y_exit },
                        .to_dir = Dir.right,
                        .len = dists[j_right],
                    });
                }
            }
            for (0..self.width) |x_exit| {
                const y_bot: usize = self.height;
                const j_bot = horizontal_nodes + y_bot * self.width + x_exit;
                if (dists[j_bot] < infinity) {
                    try paths.append(allocator, .{
                        .from = .{ x, y },
                        .from_dir = Dir.up,
                        .to = .{
                            x_exit,
                            y_bot - 1,
                        },
                        .to_dir = Dir.down,
                        .len = dists[j_bot],
                    });
                }
            }
        }
        // from all bottom to all right
        for (0..self.width) |x| {
            const y = self.height - 1;
            const i = horizontal_nodes + (y + 1) * self.width + x;
            const dists = try self.findPaths0(allocator, i, mundane_rooms);
            defer allocator.free(dists);
            for (0..self.height) |y_exit| {
                const j_right = y_exit * (self.width + 1) + self.width;
                if (dists[j_right] < infinity) {
                    try paths.append(allocator, .{
                        .from = .{ x, y },
                        .from_dir = Dir.down,
                        .to = .{ self.width - 1, y_exit },
                        .to_dir = Dir.right,
                        .len = dists[j_right],
                    });
                }
            }
        }
    }

    fn findPathsN(
        self: *const RecursiveRoom,
        allocator: Allocator,
        nodes: []RecursiveNode,
        start: usize,
    ) ![]u64 {
        _ = self;
        const dist = try allocator.alloc(u64, nodes.len);
        errdefer allocator.free(dist);
        const infinity: u64 = std.math.maxInt(u64);
        @memset(dist, infinity);
        dist[start] = 0;
        // TODO: maybe use a priority queue instead of searching for min dist every time
        var queue: std.ArrayList(usize) = try .initCapacity(allocator, nodes.len);
        defer queue.deinit(allocator);
        for (try queue.addManyAsSliceBounded(nodes.len), 0..) |*el, i| {
            el.* = i;
        }
        while (queue.items.len > 0) {
            var min_i: usize = undefined;
            var min_dist = infinity;
            var queue_i: usize = 0;
            for (queue.items, 0..) |i, j| {
                if (dist[i] < min_dist) {
                    min_dist = dist[i];
                    min_i = i;
                    queue_i = j;
                }
            }
            if (min_dist == infinity) break; // remaining nodes are unreachable
            _ = queue.swapRemove(queue_i);
            const node = nodes[min_i];
            for (node.edges()) |edge| {
                const alt = min_dist + edge.len;
                if (alt < dist[edge.to]) {
                    dist[edge.to] = alt;
                }
            }
        }
        return dist;
    }

    fn buildPathsN(
        self: *const RecursiveRoom,
        allocator: Allocator,
        level: u8,
        option: PathOption,
        recursive_rooms: *RecursiveRoomMap,
        mundane_rooms: *const MundaneRoomMap,
    ) BuildError!void {
        std.debug.assert(self.paths.items.len > level);
        const infinity: u64 = std.math.maxInt(u64);
        const paths = &self.paths.items[level];
        // convert array of room names to array of room pointers
        const rooms = try allocator.alloc(*RecursiveRoom, self.children.items.len);
        defer allocator.free(rooms);
        for (self.children.items, 0..) |child, i| {
            rooms[i] = recursive_rooms.getPtr(child) orelse return error.RoomNotFound;
        }
        // build paths of all child rooms
        for (rooms) |room| {
            try room.buildPaths(allocator, level - 1, .all, recursive_rooms, mundane_rooms);
        }
        // NOTE: here we don't have a fixed number of nodes
        // for each path in each room, create 2 nodes and merge overlapping nodes
        // TODO: check if perf improves if we delete dead ends first
        var nodes: std.ArrayList(RecursiveNode) = .empty;
        defer nodes.deinit(allocator);
        // create all nodes
        var left_nodes: std.ArrayList(usize) = .empty;
        defer left_nodes.deinit(allocator);
        var right_nodes: std.ArrayList(usize) = .empty;
        defer right_nodes.deinit(allocator);
        var top_nodes: std.ArrayList(usize) = .empty;
        defer top_nodes.deinit(allocator);
        var bottom_nodes: std.ArrayList(usize) = .empty;
        defer bottom_nodes.deinit(allocator);
        const end_dim = std.math.pow(u64, self.width, level + 1) - 1;
        for (rooms, 0..) |room, i| {
            const room_x = @mod(i, self.width);
            const room_y = @divFloor(i, self.width);
            // NOTE: we assume here all rooms have the same width and height
            // T0: final width = 5 (each mundane room is just 1), T1: final width = 25 -> i * width ^ level
            const room_size = std.math.pow(u64, self.width, level);
            const room_pos: PathPoint = .{ room_x * room_size, room_y * room_size };
            const child_paths = room.paths.items[level - 1].items;
            for (child_paths) |path| {
                const pos1, const dir1 = normalize(path.from + room_pos, path.from_dir);
                const pos2, const dir2 = normalize(path.to + room_pos, path.to_dir);
                std.debug.assert(@reduce(.Or, pos1 != pos2) or dir1 != dir2);
                // find or insert nodes
                const index1 = try findOrPutNode(allocator, &nodes, pos1, dir1);
                const index2 = try findOrPutNode(allocator, &nodes, pos2, dir2);
                // create all edges
                nodes.items[index1].addEdge(index2, path.len);
                nodes.items[index2].addEdge(index1, path.len);
                // remember left, top, right and bottom nodes
                if (pos1[0] == 0 and dir1 == .left) {
                    if (mem.indexOfScalar(usize, left_nodes.items, index1) == null) {
                        try left_nodes.append(allocator, index1);
                    }
                }
                if (pos2[0] == 0 and dir2 == .left) {
                    if (mem.indexOfScalar(usize, left_nodes.items, index2) == null) {
                        try left_nodes.append(allocator, index2);
                    }
                }
                if (pos1[0] == end_dim and dir1 == .right) {
                    if (mem.indexOfScalar(usize, right_nodes.items, index1) == null) {
                        try right_nodes.append(allocator, index1);
                    }
                }
                if (pos2[0] == end_dim and dir2 == .right) {
                    if (mem.indexOfScalar(usize, right_nodes.items, index2) == null) {
                        try right_nodes.append(allocator, index2);
                    }
                }
                if (option == .horizontal) continue; // skip top and bottom nodes
                if (pos1[1] == 0 and dir1 == .up) {
                    if (mem.indexOfScalar(usize, top_nodes.items, index1) == null) {
                        try top_nodes.append(allocator, index1);
                    }
                }
                if (pos2[1] == 0 and dir2 == .up) {
                    if (mem.indexOfScalar(usize, top_nodes.items, index2) == null) {
                        try top_nodes.append(allocator, index2);
                    }
                }
                if (pos1[1] == end_dim and dir1 == .down) {
                    if (mem.indexOfScalar(usize, bottom_nodes.items, index1) == null) {
                        try bottom_nodes.append(allocator, index1);
                    }
                }
                if (pos2[1] == end_dim and dir2 == .down) {
                    if (mem.indexOfScalar(usize, bottom_nodes.items, index2) == null) {
                        try bottom_nodes.append(allocator, index2);
                    }
                }
            }
        }
        if (debug_recursive) {
            std.debug.print("{c}{d}: nodes:\n", .{ self.name, level });
            for (nodes.items, 0..) |node, i| {
                std.debug.print("  {d}: {any} {any}, edges: {any}\n", .{ i, node.pos, node.dir, node.edges() });
            }
            std.debug.print("{c}{d}: left   nodes: {any}\n", .{ self.name, level, left_nodes.items });
            std.debug.print("{c}{d}: top    nodes: {any}\n", .{ self.name, level, top_nodes.items });
            std.debug.print("{c}{d}: right  nodes: {any}\n", .{ self.name, level, right_nodes.items });
            std.debug.print("{c}{d}: bottom nodes: {any}\n", .{ self.name, level, bottom_nodes.items });
        }
        // for all left entrances of all left rooms, find paths to all top, right and bottom entrances and exits
        for (left_nodes.items) |start| {
            const dists = try self.findPathsN(allocator, nodes.items, start);
            defer allocator.free(dists);
            inline for (.{ top_nodes.items, right_nodes.items, bottom_nodes.items }) |end_nodes| {
                for (end_nodes) |end| {
                    if (dists[end] < infinity) {
                        const start_node = nodes.items[start];
                        const end_node = nodes.items[end];
                        try paths.append(allocator, .{
                            .from = start_node.pos,
                            .from_dir = start_node.dir,
                            .to = end_node.pos,
                            .to_dir = end_node.dir,
                            .len = dists[end],
                        });
                    }
                }
            }
        }
        // for all top entrances and exits of all top rooms, find paths to all right and bottom entrances and exits
        for (top_nodes.items) |start| {
            const dists = try self.findPathsN(allocator, nodes.items, start);
            defer allocator.free(dists);
            inline for (.{ right_nodes.items, bottom_nodes.items }) |end_nodes| {
                for (end_nodes) |end| {
                    if (dists[end] < infinity) {
                        const start_node = nodes.items[start];
                        const end_node = nodes.items[end];
                        try paths.append(allocator, .{
                            .from = start_node.pos,
                            .from_dir = start_node.dir,
                            .to = end_node.pos,
                            .to_dir = end_node.dir,
                            .len = dists[end],
                        });
                    }
                }
            }
        }
        // for all bottom entrances and exits of all bottom rooms, find paths to all right entrances and exits
        for (bottom_nodes.items) |start| {
            const dists = try self.findPathsN(allocator, nodes.items, start);
            defer allocator.free(dists);
            inline for (.{right_nodes.items}) |end_nodes| {
                for (end_nodes) |end| {
                    if (dists[end] < infinity) {
                        const start_node = nodes.items[start];
                        const end_node = nodes.items[end];
                        try paths.append(allocator, .{
                            .from = start_node.pos,
                            .from_dir = start_node.dir,
                            .to = end_node.pos,
                            .to_dir = end_node.dir,
                            .len = dists[end],
                        });
                    }
                }
            }
        }
        if (debug_recursive) {
            std.debug.print("{c}{d}: {d} paths\n", .{ self.name, level, paths.items.len });
        }
    }

    pub fn buildPaths(
        self: *RecursiveRoom,
        allocator: Allocator,
        level: u8,
        option: PathOption,
        recursive_rooms: *RecursiveRoomMap,
        mundane_rooms: *const MundaneRoomMap,
    ) BuildError!void {
        std.debug.assert(self.paths.items.len == self.paths_done.items.len);
        if (self.paths.items.len <= level) {
            const n = level + 1 - self.paths.items.len;
            try self.paths.appendNTimes(allocator, .empty, n);
            try self.paths_done.appendNTimes(allocator, false, n);
        }
        if (self.paths_done.items[level]) {
            return; // already generated
        }
        defer self.paths_done.items[level] = true;
        defer if (debug_recursive) {
            // print all found paths on return
            for (self.paths.items[level].items) |path| {
                std.debug.print("{c}{d}: {any} {any} -> {any} {any}: {d}\n", .{
                    self.name, level,
                    path.from, path.from_dir,
                    path.to,   path.to_dir,
                    path.len,
                });
                std.debug.assert(@reduce(.And, path.from != path.to) or path.from_dir != path.to_dir);
            }
        };
        if (level == 0) {
            try self.buildPaths0(allocator, option, mundane_rooms);
        } else {
            try self.buildPathsN(allocator, level, option, recursive_rooms, mundane_rooms);
        }
    }
};

const MundaneRoom = struct {
    distances: [4][4]?u8,
    tiles: if (debug_mundane) []u8 else void,
    width: if (debug_mundane) usize else void,

    const empty: MundaneRoom = .{
        .distances = @splat(@splat(null)),
        .tiles = if (debug_mundane) &.{} else {},
        .width = if (debug_mundane) 0 else {},
    };

    pub fn deinit(self: *MundaneRoom, allocator: Allocator) void {
        if (debug_mundane and self.tiles.len > 0) {
            self.width = 0;
            allocator.free(self.tiles);
            self.tiles = &.{};
        }
    }

    pub fn getDistance(self: *const MundaneRoom, from: Dir, to: Dir) ?u8 {
        return self.distances[@backingInt(from)][@backingInt(to)];
    }

    pub fn putDistance(self: *MundaneRoom, from: Dir, to: Dir, distance: ?u8) void {
        std.debug.assert(self.distances[@backingInt(from)][@backingInt(to)] == null);
        std.debug.assert(self.distances[@backingInt(to)][@backingInt(from)] == null);
        self.distances[@backingInt(from)][@backingInt(to)] = distance;
        self.distances[@backingInt(to)][@backingInt(from)] = distance;
    }
};

const MundaneRoomMaker = struct {
    tiles: std.ArrayList(Tile),
    width: usize,
    height: usize,

    const Tile = enum {
        wall,
        floor,
    };

    const Point = @Vector(2, u8);

    pub fn init() MundaneRoomMaker {
        return .{
            .tiles = .empty,
            .width = 0,
            .height = 0,
        };
    }

    pub fn deinit(self: *MundaneRoomMaker, allocator: Allocator) void {
        self.tiles.deinit(allocator);
    }

    pub fn clear(self: *MundaneRoomMaker) void {
        self.tiles.clearRetainingCapacity();
        self.width = 0;
        self.height = 0;
    }

    pub fn appendRow(self: *MundaneRoomMaker, allocator: Allocator, line: []const u8) !void {
        if (line.len == 0) return error.EmptyLine;
        if (self.height == 0) {
            std.debug.assert(self.width == 0);
            if (@mod(line.len, 2) != 1) return error.WidthNotOdd;
            try self.tiles.ensureTotalCapacityPrecise(allocator, line.len * line.len);
            self.width = line.len;
        }
        if (line.len != self.width) return error.BadLine;
        errdefer self.tiles.shrinkRetainingCapacity(self.width * self.height);
        for (line) |c| {
            self.tiles.appendAssumeCapacity(switch (c) {
                '.' => Tile.floor,
                '#' => Tile.wall,
                else => {
                    return error.BadTile;
                },
            });
        }
        self.height += 1;
    }

    pub fn make(self: *const MundaneRoomMaker, allocator: Allocator) !MundaneRoom {
        if (self.width == 0) return error.NoData;
        if (self.height != self.width) return error.NotSquare;
        var res = MundaneRoom.empty;
        const left: Point = .{ 0, @intCast(@divFloor(self.height, 2)) };
        const right: Point = .{ @intCast(self.width - 1), @intCast(@divFloor(self.height, 2)) };
        const top: Point = .{ @intCast(@divFloor(self.width, 2)), 0 };
        const bottom: Point = .{ @intCast(@divFloor(self.width, 2)), @intCast(self.height - 1) };
        inline for (.{ left, right, top, bottom }) |p| {
            if (self.get(p) != .floor) return error.BadExit;
        }
        const left_up, const left_right = try self.bfs2(allocator, left, .{ top, right });
        const top_right, const top_down = try self.bfs2(allocator, top, .{ right, bottom });
        const bottom_left, const bottom_right = try self.bfs2(allocator, bottom, .{ left, right });
        // NOTE: we leave left-left, up-up, etc. as unreachable
        res.putDistance(.left, .up, left_up);
        res.putDistance(.left, .right, left_right);
        res.putDistance(.up, .right, top_right);
        res.putDistance(.up, .down, top_down);
        res.putDistance(.down, .left, bottom_left);
        res.putDistance(.down, .right, bottom_right);
        if (debug_mundane) {
            res.tiles = try allocator.alloc(u8, self.tiles.items.len);
            for (self.tiles.items, 0..) |tile, i| {
                res.tiles[i] = if (tile == .floor) '.' else '#';
            }
            res.width = self.width;
        }
        return res;
    }

    fn get(self: *const MundaneRoomMaker, at: Point) Tile {
        return self.tiles.items[at[1] * self.width + at[0]];
    }

    fn bfs2(self: *const MundaneRoomMaker, allocator: Allocator, start: Point, stop: [2]Point) ![2]?u8 {
        var res: [2]?u8 = @splat(null);
        var explored = try allocator.alloc(bool, self.width * self.height);
        @memset(explored, false);
        defer allocator.free(explored);
        const Node = struct {
            point: Point,
            distance: u8,
        };
        var queue: std.Deque(Node) = try .initCapacity(allocator, 4);
        defer queue.deinit(allocator);
        queue.pushBackAssumeCapacity(.{ .distance = 0, .point = start });
        explored[self.width * start[1] + start[0]] = true;
        while (queue.popFront()) |node| {
            if (@reduce(.And, node.point == stop[0]) and res[0] == null) {
                res[0] = node.distance;
                if (res[1] != null) break; // done
            }
            if (@reduce(.And, node.point == stop[1]) and res[1] == null) {
                res[1] = node.distance;
                if (res[0] != null) break; // done
            }
            inline for (.{ left_of, right_of, up_of, down_of }) |f| {
                if (f(self, node.point)) |next| {
                    const i = self.width * next[1] + next[0];
                    if (!explored[i]) {
                        explored[i] = true;
                        try queue.pushBack(allocator, .{
                            .point = next,
                            .distance = node.distance + 1,
                        });
                    }
                }
            }
        }
        return res;
    }

    fn left_of(self: *const MundaneRoomMaker, p: Point) ?Point {
        if (p[0] > 0 and self.tiles.items[self.width * p[1] + p[0] - 1] == .floor) {
            return .{ p[0] - 1, p[1] };
        }
        return null;
    }

    fn right_of(self: *const MundaneRoomMaker, p: Point) ?Point {
        if (p[0] < self.width - 1 and self.tiles.items[self.width * p[1] + p[0] + 1] == .floor) {
            return .{ p[0] + 1, p[1] };
        }
        return null;
    }

    fn up_of(self: *const MundaneRoomMaker, p: Point) ?Point {
        if (p[1] > 0 and self.tiles.items[self.width * (p[1] - 1) + p[0]] == .floor) {
            return .{ p[0], p[1] - 1 };
        }
        return null;
    }

    fn down_of(self: *const MundaneRoomMaker, p: Point) ?Point {
        std.debug.assert(self.height == self.width);
        if (p[1] < self.width - 1 and self.tiles.items[self.width * (p[1] + 1) + p[0]] == .floor) {
            return .{ p[0], p[1] + 1 };
        }
        return null;
    }
};

/// helper to print the distances grid for level = 0 to stderr
fn printDists0(dists: []const usize, width: usize, height: usize) void {
    const horizontal_count = height * (width + 1);
    const infinity: u64 = std.math.maxInt(u64);
    for (0..height + 1) |y| {
        for (0..width) |x| {
            // vertical nodes
            const i = horizontal_count + y * width + x;
            if (dists[i] == infinity) {
                std.debug.print("      ", .{});
            } else {
                std.debug.print("   {d:2} ", .{dists[i]});
            }
        }
        std.debug.print("\n", .{});
        if (y >= height) break;
        for (0..width) |x| {
            // horizontal nodes
            const i = y * (width + 1) + x;
            if (dists[i] == infinity) {
                std.debug.print("   [] ", .{});
            } else {
                std.debug.print("{d:2} [] ", .{dists[i]});
            }
        }
        {
            // last horizontal node
            const i = y * (width + 1) + width;
            if (dists[i] == infinity) {
                std.debug.print("  ", .{});
            } else {
                std.debug.print("{d:2}", .{dists[i]});
            }
        }
        std.debug.print("\n", .{});
    }
}

fn shortestHorizontalPath(
    allocator: Allocator,
    name: u8,
    level: u8,
    recursive_rooms: *RecursiveRoomMap,
    mundane_rooms: *MundaneRoomMap,
) !usize {
    const room = recursive_rooms.getPtr(name) orelse return error.NoSuchRoom;
    // NOTE: we assume there is only a limited number of paths that actually work, so we build all paths first
    try room.buildPaths(allocator, level, .horizontal, recursive_rooms, mundane_rooms);
    const infinity: u64 = std.math.maxInt(u64);
    var min: u64 = infinity;
    std.debug.assert(room.paths.items.len > level and room.paths_done.items.len > level);
    std.debug.assert(room.paths_done.items[level]);
    for (room.paths.items[level].items) |path| {
        if (path.len < min and path.from_dir == .left and path.to_dir == .right)
            min = path.len;
    }
    if (min == infinity) return error.PathNotFound;
    return min - 1;
}

const InputParser = struct {
    stage: ParseStage,
    room_name: u8,
    current_recursive_room: *RecursiveRoom,
    maker: MundaneRoomMaker,
    allocator: Allocator,
    mundane_rooms: MundaneRoomMap,
    recursive_rooms: RecursiveRoomMap,

    const ParseStage = enum {
        name,
        spacer,
        recursive,
        mundane,
    };

    pub fn init(allocator: Allocator) !InputParser {
        return .{
            .stage = ParseStage.name,
            .room_name = 0,
            .current_recursive_room = undefined,
            .maker = .init(),
            .allocator = allocator,
            .mundane_rooms = .init(allocator),
            .recursive_rooms = .init(allocator),
        };
    }

    pub fn deinit(self: *InputParser) void {
        {
            var it = self.recursive_rooms.valueIterator();
            while (it.next()) |room| room.deinit(self.allocator);
            self.recursive_rooms.deinit();
        }
        {
            var it = self.mundane_rooms.valueIterator();
            while (it.next()) |room| room.deinit(self.allocator);
            self.mundane_rooms.deinit();
        }
        self.maker.deinit(self.allocator);
    }

    fn parseLine(self: *InputParser, line: []u8) !void {
        switch (self.stage) {
            .name => {
                if (line.len == 0) return; // wait for next name line
                self.room_name = line[6];
                const e = try self.recursive_rooms.getOrPutValue(self.room_name, .init(self.room_name));
                self.current_recursive_room = e.value_ptr;
                self.stage = ParseStage.spacer;
            },
            .spacer => {
                std.debug.assert(line.len == 0);
                self.stage = ParseStage.recursive;
            },
            .recursive => {
                if (line.len > 0) { // room line
                    try self.current_recursive_room.appendRow(self.allocator, line);
                } else { // room done
                    self.stage = ParseStage.mundane;
                }
            },
            .mundane => {
                if (line.len > 0) { // room line
                    try self.maker.appendRow(self.allocator, line);
                } else { // room done -> create and reset
                    const room = try self.maker.make(self.allocator);
                    self.maker.clear();
                    try self.mundane_rooms.put(self.room_name, room);
                    self.stage = ParseStage.name;
                }
            },
        }
    }

    fn finalize(self: *InputParser) !void {
        if (self.maker.height > 0) { // EOF finished another room
            std.debug.assert(self.stage == .mundane);
            const room = try self.maker.make(self.allocator);
            self.maker.clear();
            try self.mundane_rooms.put(self.room_name, room);
        } else {
            std.debug.assert(self.stage == .name);
        }
    }

    pub fn parse(self: *InputParser, reader: *Io.Reader) !void {
        while (try reader.takeDelimiter('\n')) |line| {
            try self.parseLine(line);
        }
        try self.finalize();
    }
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buf: [48]u8 = undefined;
    var outw = Io.File.stdout().writer(io, &stdout_buf);
    const stdout = &outw.interface;
    defer stdout.flush() catch {};

    const allocator = init.gpa;

    var read_buf: [4096]u8 = undefined;
    var file = try std.Io.Dir.cwd().openFile(io, "input.txt", .{ .mode = .read_only });
    defer file.close(io);
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;

    var inputParser = try InputParser.init(allocator);
    defer inputParser.deinit();
    try inputParser.parse(reader);

    const recursive_rooms = &inputParser.recursive_rooms;
    const mundane_rooms = &inputParser.mundane_rooms;
    const result1 = try shortestHorizontalPath(allocator, 'T', 8, recursive_rooms, mundane_rooms);
    try stdout.print("Part1: {d}\n", .{result1});
}

test "sample" {
    const allocator = std.testing.allocator;
    const sample =
        \\Room "T":
        \\
        \\92tt9
        \\2929t
        \\TTt2T
        \\ttt29
        \\99t9t
        \\
        \\##.##
        \\##..#
        \\..#..
        \\#...#
        \\##.##
        \\
        \\
        \\Room "t":
        \\
        \\t9tt9
        \\9t2tt
        \\t9t9t
        \\tt22t
        \\9tt29
        \\
        \\##.##
        \\##..#
        \\..#..
        \\#..##
        \\##.##
        \\
        \\
        \\Room "9":
        \\
        \\92229
        \\ttt9t
        \\t2ttt
        \\t9t29
        \\9tt9t
        \\
        \\##.##
        \\###.#
        \\..#..
        \\#.###
        \\##.##
        \\
        \\
        \\Room "2":
        \\
        \\92299
        \\222t2
        \\222t2
        \\9t222
        \\29229
        \\
        \\##.##
        \\#..##
        \\..#..
        \\##..#
        \\##.##
    ;

    var reader = std.Io.Reader.fixed(sample);

    var inputParser = try InputParser.init(allocator);
    defer inputParser.deinit();
    try inputParser.parse(&reader);

    const recursive_rooms = &inputParser.recursive_rooms;
    const mundane_rooms = &inputParser.mundane_rooms;
    const result1 = try shortestHorizontalPath(allocator, 'T', 0, recursive_rooms, mundane_rooms);
    try std.testing.expectEqual(40, result1);
    const result2 = try shortestHorizontalPath(allocator, 'T', 8, recursive_rooms, mundane_rooms);
    try std.testing.expectEqual(19472200, result2);
}
