const std = @import("std");
const tlso = @import("tls/openssl.zig");

const Io = std.Io;
const net = Io.net;

/// Defaults kept as public constants so callers can tune connection behaviour.
pub const default_connect_retries: u32 = 20;
pub const default_connect_backoff_ms: i64 = 1_000;

/// A frame body comes from the network, so cap it before allocating. 16 MiB is
/// well above any legitimate CQL result from the small queries this client sends.
const max_frame_bytes: usize = 16 * 1024 * 1024;
const max_columns: usize = 4_096;
const max_rows: usize = 100_000;

/// Apache Cassandra native protocol v4 client (binary CQL) on `std.Io.net`.
/// It covers STARTUP/AUTH, QUERY with consistency ONE and no bound values, plus
/// Rows result decoding. Compression, prepared statements, batches and paging
/// are intentionally out of scope.
pub const Consistency = enum(u16) {
    any = 0x0000,
    one = 0x0001,
    two = 0x0002,
    three = 0x0003,
    quorum = 0x0004,
    all = 0x0005,
    local_quorum = 0x0006,
    each_quorum = 0x0007,
    local_one = 0x000A,
};

const Opcode = struct {
    const startup: u8 = 0x01;
    const ready: u8 = 0x02;
    const authenticate: u8 = 0x03;
    const query: u8 = 0x07;
    const result: u8 = 0x08;
    const error_code: u8 = 0x00;
    const auth_response: u8 = 0x0F;
    const auth_success: u8 = 0x10;
};

/// A decoded result column value. `data` is owned by the `QueryResult`.
pub const Cell = struct {
    type_id: i32,
    data: ?[]u8,
};

/// A result column descriptor.
pub const Column = struct {
    name: []const u8,
    type_id: i32,
};

pub const Row = struct {
    cells: []Cell,
};

pub const QueryResult = struct {
    allocator: std.mem.Allocator,
    columns: []Column,
    rows: []Row,

    pub fn deinit(self: *QueryResult) void {
        for (self.columns) |c| {
            self.allocator.free(c.name);
        }
        self.allocator.free(self.columns);
        for (self.rows) |r| {
            for (r.cells) |c| {
                if (c.data) |d| {
                    self.allocator.free(d);
                }
            }
            self.allocator.free(r.cells);
        }
        self.allocator.free(self.rows);
    }

    /// Render the rows as a JSON array of objects, using `alloc` for the output.
    pub fn toJson(self: *const QueryResult, alloc: std.mem.Allocator) ![]u8 {
        var buf: std.array_list.Managed(u8) = .init(alloc);
        errdefer buf.deinit();
        try buf.append('[');
        for (self.rows, 0..) |row, ri| {
            if (ri > 0) {
                try buf.append(',');
            }
            try buf.append('{');
            for (row.cells, self.columns, 0..) |cell, col, ci| {
                if (ci > 0) {
                    try buf.append(',');
                }
                try writeJsonString(&buf, alloc, col.name);
                try buf.append(':');
                try writeValue(&buf, alloc, cell);
            }
            try buf.append('}');
        }
        try buf.append(']');
        return buf.toOwnedSlice();
    }
};

/// Everything the connection needs. `io` is supplied by the caller so the
/// module never installs a global reactor of its own.
pub const Options = struct {
    io: Io,
    contact_points: []const u8,
    user: []const u8 = "cassandra",
    pass: []const u8 = "cassandra",
    keyspace: ?[]const u8 = null,
    connect_retries: u32 = default_connect_retries,
    connect_backoff_ms: i64 = default_connect_backoff_ms,
    tls_enabled: bool = false,
    tls_verify: bool = false,
    tls_ca_path: ?[]const u8 = null,
    tls_server_name: ?[]const u8 = null,
    tls_cert_file: ?[]const u8 = null,
    tls_key_file: ?[]const u8 = null,
};

/// The connection owns copies of every string in `Options`, so the caller may
/// free its config buffers immediately after `init`.
pub const Connection = struct {
    allocator: std.mem.Allocator,
    io: Io,
    stream: net.Stream,
    stream_reader: net.Stream.Reader,
    stream_writer: net.Stream.Writer,
    buf: []u8,
    read_buf: []u8,
    write_buf: []u8,
    tls: ?tlso.TlsStream = null,
    reader: *Io.Reader,
    writer: *Io.Writer,
    tls_read_buf: []u8,
    tls_write_buf: []u8,
    contact_points: []u8,
    user: []u8,
    pass: []u8,
    keyspace: ?[]u8,
    tls_ca_path: ?[]u8,
    tls_server_name: ?[]u8,
    tls_cert_file: ?[]u8,
    tls_key_file: ?[]u8,
    connect_retries: u32,
    connect_backoff_ms: i64,
    tls_enabled: bool,
    tls_verify: bool,
    connected: bool = false,
    mutex: std.Io.Mutex = .init,

    const read_buffer_size = 1 << 16;
    const write_buffer_size = 1 << 16;
    const tls_buffer_size = 1 << 16;

    fn lock(self: *Connection) void {
        self.mutex.lockUncancelable(self.io);
    }

    fn unlock(self: *Connection) void {
        self.mutex.unlock(self.io);
    }

    /// Allocate and copy all caller-owned strings together, so a partial
    /// failure cannot leak the strings copied before it.
    const Owned = struct {
        contact_points: ?[]u8 = null,
        user: ?[]u8 = null,
        pass: ?[]u8 = null,
        keyspace: ?[]u8 = null,
        tls_ca_path: ?[]u8 = null,
        tls_server_name: ?[]u8 = null,
        tls_cert_file: ?[]u8 = null,
        tls_key_file: ?[]u8 = null,

        fn deinit(self: *Owned, allocator: std.mem.Allocator) void {
            inline for (@typeInfo(Owned).@"struct".field_names) |name| {
                if (@field(self, name)) |slice| {
                    allocator.free(slice);
                }
            }
        }
    };

    pub fn init(allocator: std.mem.Allocator, opts: Options) !Connection {
        var owned: Owned = .{};
        errdefer owned.deinit(allocator);
        owned.contact_points = try allocator.dupe(u8, opts.contact_points);
        owned.user = try allocator.dupe(u8, opts.user);
        owned.pass = try allocator.dupe(u8, opts.pass);
        if (opts.keyspace) |ks| {
            owned.keyspace = try allocator.dupe(u8, ks);
        }
        if (opts.tls_ca_path) |p| {
            owned.tls_ca_path = try allocator.dupe(u8, p);
        }
        if (opts.tls_server_name) |sn| {
            owned.tls_server_name = try allocator.dupe(u8, sn);
        }
        if (opts.tls_cert_file) |f| {
            owned.tls_cert_file = try allocator.dupe(u8, f);
        }
        if (opts.tls_key_file) |f| {
            owned.tls_key_file = try allocator.dupe(u8, f);
        }

        const alloc_len = read_buffer_size + write_buffer_size + (tls_buffer_size * 2);
        const buf = try allocator.alloc(u8, alloc_len);
        errdefer allocator.free(buf);
        var off: usize = 0;
        const read_buf = buf[off..][0..read_buffer_size];
        off += read_buffer_size;
        const write_buf = buf[off..][0..write_buffer_size];
        off += write_buffer_size;
        const tls_read_buf = buf[off..][0..tls_buffer_size];
        off += tls_buffer_size;
        const tls_write_buf = buf[off..][0..tls_buffer_size];

        return .{
            .allocator = allocator,
            .io = opts.io,
            .stream = undefined,
            .stream_reader = undefined,
            .stream_writer = undefined,
            .buf = buf,
            .read_buf = read_buf,
            .write_buf = write_buf,
            .tls = null,
            .reader = undefined,
            .writer = undefined,
            .tls_read_buf = tls_read_buf,
            .tls_write_buf = tls_write_buf,
            .contact_points = owned.contact_points.?,
            .user = owned.user.?,
            .pass = owned.pass.?,
            .keyspace = owned.keyspace,
            .tls_ca_path = owned.tls_ca_path,
            .tls_server_name = owned.tls_server_name,
            .tls_cert_file = owned.tls_cert_file,
            .tls_key_file = owned.tls_key_file,
            .connect_retries = opts.connect_retries,
            .connect_backoff_ms = opts.connect_backoff_ms,
            .tls_enabled = opts.tls_enabled,
            .tls_verify = opts.tls_verify,
        };
    }

    pub fn deinit(self: *Connection) void {
        if (self.tls) |*t| {
            t.close();
            self.tls = null;
        }
        if (self.connected) {
            self.stream.close(self.io);
        }
        var owned: Owned = .{
            .contact_points = self.contact_points,
            .user = self.user,
            .pass = self.pass,
            .keyspace = self.keyspace,
            .tls_ca_path = self.tls_ca_path,
            .tls_server_name = self.tls_server_name,
            .tls_cert_file = self.tls_cert_file,
            .tls_key_file = self.tls_key_file,
        };
        owned.deinit(self.allocator);
        self.allocator.free(self.buf);
    }

    fn connectHost(self: *Connection, host: []const u8, port: u16) !net.Stream {
        const addr = net.IpAddress.parse(host, port) catch try net.IpAddress.resolve(self.io, host, port);
        return try addr.connect(self.io, .{ .mode = .stream });
    }

    fn ensureConnected(self: *Connection) !void {
        if (self.connected) {
            return;
        }
        // Cassandra's native port can stay closed briefly after a healthcheck
        // passes, so retry the configured number of times before giving up.
        var attempt: u32 = 0;
        while (attempt < self.connect_retries) : (attempt += 1) {
            if (self.tryConnect()) {
                return;
            }
            try std.Io.sleep(
                self.io,
                std.Io.Duration.fromMilliseconds(self.connect_backoff_ms),
                .awake,
            );
        }
        return error.CassandraConnectionFailed;
    }

    fn tryConnect(self: *Connection) bool {
        var it = std.mem.tokenizeScalar(u8, self.contact_points, ',');
        while (it.next()) |cp| {
            const hostport = std.mem.trim(u8, cp, " ");
            const sep = std.mem.indexOfScalar(u8, hostport, ':') orelse continue;
            const host = hostport[0..sep];
            const port = std.fmt.parseInt(u16, std.mem.trim(u8, hostport[sep + 1 ..], " "), 10) catch continue;
            const stream = self.connectHost(host, port) catch continue;
            self.stream = stream;
            self.stream_reader = stream.reader(self.io, self.read_buf);
            self.stream_writer = stream.writer(self.io, self.write_buf);
            self.reader = &self.stream_reader.interface;
            self.writer = &self.stream_writer.interface;

            if (self.tls_enabled) {
                self.setupTls(self.tls_server_name orelse host) catch |e| {
                    std.log.err("cassandra tls setup failed for {s}:{d}: {any}", .{ host, port, e });
                    stream.close(self.io);
                    continue;
                };
            }

            self.handshake() catch |e| {
                std.log.err("cassandra handshake failed for {s}:{d}: {any}", .{ host, port, e });
                if (self.tls) |*t| {
                    t.close();
                    self.tls = null;
                }
                stream.close(self.io);
                continue;
            };
            self.connected = true;
            return true;
        }
        return false;
    }

    fn handshake(self: *Connection) !void {
        var body = std.array_list.Managed(u8).init(self.allocator);
        defer body.deinit();
        const entries = [_]struct { k: []const u8, v: []const u8 }{.{
            .k = "CQL_VERSION",
            .v = "3.0.0",
        }};
        try writeStringMap(&body, entries[0..]);
        try self.writeFrame(Opcode.startup, body.items);

        const resp = try self.readFrame();
        defer self.allocator.free(resp.body);
        switch (resp.opcode) {
            Opcode.ready => {},
            Opcode.authenticate => {
                var token = std.array_list.Managed(u8).init(self.allocator);
                defer token.deinit();
                try token.append(0);
                try token.appendSlice(self.user);
                try token.append(0);
                try token.appendSlice(self.pass);

                var fb = std.array_list.Managed(u8).init(self.allocator);
                defer fb.deinit();
                try writeBytes(&fb, token.items);
                try self.writeFrame(Opcode.auth_response, fb.items);

                const resp2 = try self.readFrame();
                defer self.allocator.free(resp2.body);
                if (resp2.opcode != Opcode.ready and resp2.opcode != Opcode.auth_success) {
                    return error.CassandraAuthFailed;
                }
            },
            Opcode.error_code => return error.CassandraStartupError,
            else => return error.CassandraProtocolError,
        }

        // Pin the session to the keyspace while holding the connect lock, so
        // callers never need to qualify table names in later statements.
        if (self.keyspace) |ks| {
            const use_cql = try std.fmt.allocPrint(self.allocator, "USE {s}", .{ks});
            defer self.allocator.free(use_cql);
            var use_body = std.array_list.Managed(u8).init(self.allocator);
            defer use_body.deinit();
            try writeLongString(&use_body, use_cql);
            var cf: [3]u8 = undefined;
            std.mem.writeInt(u16, cf[0..2], @backingInt(Consistency.one), .big);
            cf[2] = 0x00;
            try use_body.appendSlice(&cf);
            try self.writeFrame(Opcode.query, use_body.items);

            const use_resp = try self.readFrame();
            defer self.allocator.free(use_resp.body);
            if (use_resp.opcode == Opcode.error_code) {
                return error.CassandraQueryError;
            }
            if (use_resp.opcode != Opcode.result) {
                return error.CassandraProtocolError;
            }
        }
    }

    pub fn query(self: *Connection, cql: []const u8) !QueryResult {
        self.lock();
        defer self.unlock();
        try self.ensureConnected();

        var body = std.array_list.Managed(u8).init(self.allocator);
        defer body.deinit();
        try writeLongString(&body, cql);
        var cf: [3]u8 = undefined;
        std.mem.writeInt(u16, cf[0..2], @backingInt(Consistency.one), .big);
        cf[2] = 0x00;
        try body.appendSlice(&cf);
        try self.writeFrame(Opcode.query, body.items);

        const resp = try self.readFrame();
        defer self.allocator.free(resp.body);
        if (resp.opcode == Opcode.error_code) {
            return error.CassandraQueryError;
        }
        if (resp.opcode != Opcode.result) {
            return error.CassandraProtocolError;
        }

        return try parseResult(self.allocator, resp.body);
    }

    fn writeFrame(self: *Connection, opcode: u8, body: []const u8) !void {
        const writer = self.writer;
        var header: [9]u8 = undefined;
        header[0] = 0x04;
        header[1] = 0x00;
        header[2] = 0x00;
        header[3] = 0x00;
        header[4] = opcode;
        std.mem.writeInt(u32, header[5..9], @intCast(body.len), .big);
        try writer.writeAll(&header);
        try writer.writeAll(body);
        try writer.flush();
    }

    fn readFrame(self: *Connection) !struct { opcode: u8, body: []u8 } {
        const reader = self.reader;
        var header: [9]u8 = undefined;
        try reader.readSliceAll(&header);
        const opcode = header[4];
        const len = std.mem.readInt(u32, header[5..9], .big);
        if (len > max_frame_bytes) {
            return error.CassandraFrameTooLarge;
        }
        const body = try self.allocator.alloc(u8, @intCast(len));
        errdefer self.allocator.free(body);
        try reader.readSliceAll(body);
        return .{ .opcode = opcode, .body = body };
    }

    /// Upgrade the connected stream to TLS and repoint reader/writer at the
    /// OpenSSL-backed interfaces. The CQL code above stays unchanged.
    fn setupTls(self: *Connection, host: []const u8) !void {
        self.tls = try tlso.TlsStream.handshake(
            self.stream,
            self.tls_read_buf,
            self.tls_write_buf,
            .{
                .verify = self.tls_verify,
                .ca_path = self.tls_ca_path,
                .server_name = if (self.tls_server_name) |sn| sn else host,
                .identity = self.tls_verify,
                .cert_file = self.tls_cert_file,
                .key_file = self.tls_key_file,
            },
        );
        self.reader = &self.tls.?.reader.interface;
        self.writer = &self.tls.?.writer.interface;
    }
};

fn writeInt16(list: *std.array_list.Managed(u8), v: u16) !void {
    var buf: [2]u8 = undefined;
    std.mem.writeInt(u16, &buf, v, .big);
    try list.appendSlice(&buf);
}

fn writeInt32(list: *std.array_list.Managed(u8), v: u32) !void {
    var buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &buf, v, .big);
    try list.appendSlice(&buf);
}

fn writeString(list: *std.array_list.Managed(u8), s: []const u8) !void {
    try writeInt16(list, @intCast(s.len));
    try list.appendSlice(s);
}

fn writeLongString(list: *std.array_list.Managed(u8), s: []const u8) !void {
    try writeInt32(list, @intCast(s.len));
    try list.appendSlice(s);
}

fn writeBytes(list: *std.array_list.Managed(u8), b: []const u8) !void {
    try writeInt32(list, @intCast(b.len));
    try list.appendSlice(b);
}

fn writeStringMap(list: *std.array_list.Managed(u8), entries: anytype) !void {
    try writeInt16(list, @intCast(entries.len));
    for (entries) |e| {
        try writeString(list, e.k);
        try writeString(list, e.v);
    }
}

const Cursor = struct {
    buf: []const u8,
    pos: usize,

    fn take(self: *Cursor, n: usize) ![]const u8 {
        if (n > self.buf.len - self.pos) {
            return error.CassandraProtocolError;
        }
        const s = self.buf[self.pos..][0..n];
        self.pos += n;
        return s;
    }

    fn rdI32(self: *Cursor) !i32 {
        const raw = try self.take(4);
        return std.mem.readInt(i32, @ptrCast(raw.ptr), .big);
    }

    fn rdI16(self: *Cursor) !i16 {
        const raw = try self.take(2);
        return std.mem.readInt(i16, @ptrCast(raw.ptr), .big);
    }

    fn string(self: *Cursor) ![]const u8 {
        const n = try self.rdI16();
        if (n < 0) {
            return error.CassandraProtocolError;
        }
        return self.take(@intCast(n));
    }

    fn bytes(self: *Cursor) !?[]const u8 {
        const n = try self.rdI32();
        if (n < 0) {
            return null;
        }
        return try self.take(@intCast(n));
    }
};

/// Skip the type parameters that follow a CQL type id so the next column can
/// be read. Lists, sets, maps, UDTs and tuples carry nested type options.
fn parseTypeOption(cur: *Cursor) !i32 {
    const id = try cur.rdI16();
    switch (id) {
        0 => _ = try cur.string(),
        32, 33 => _ = try parseTypeOption(cur),
        34 => {
            _ = try parseTypeOption(cur);
            _ = try parseTypeOption(cur);
        },
        24 => {
            _ = try cur.string();
            _ = try cur.string();
            const n = try cur.rdI16();
            if (n < 0) {
                return error.CassandraProtocolError;
            }
            var i: i16 = 0;
            while (i < n) : (i += 1) {
                _ = try cur.string();
                _ = try parseTypeOption(cur);
            }
        },
        25 => {
            const n = try cur.rdI16();
            if (n < 0) {
                return error.CassandraProtocolError;
            }
            var i: i16 = 0;
            while (i < n) : (i += 1) {
                _ = try parseTypeOption(cur);
            }
        },
        else => {},
    }
    return id;
}

fn parseResult(alloc: std.mem.Allocator, body: []const u8) !QueryResult {
    var cur = Cursor{ .buf = body, .pos = 0 };
    const kind = try cur.rdI32();
    if (kind != 2) {
        return QueryResult{ .allocator = alloc, .columns = &.{}, .rows = &.{} };
    }

    const flags = try cur.rdI32();
    const colcount = try cur.rdI32();
    if (colcount < 0 or colcount > max_columns) {
        return error.CassandraInvalidResult;
    }
    const global_spec = (flags & 0x0001) != 0;

    if (global_spec) {
        _ = try cur.string();
        _ = try cur.string();
    }

    const columns = try alloc.alloc(Column, @intCast(colcount));
    var built_columns: usize = 0;
    errdefer {
        for (columns[0..built_columns]) |col| {
            alloc.free(col.name);
        }
        alloc.free(columns);
    }
    var i: usize = 0;
    while (i < columns.len) : (i += 1) {
        if (!global_spec) {
            _ = try cur.string();
            _ = try cur.string();
        }
        const name = try alloc.dupe(u8, try cur.string());
        columns[i] = .{ .name = name, .type_id = 0 };
        built_columns += 1;
        columns[i].type_id = try parseTypeOption(&cur);
    }

    const rowcount = try cur.rdI32();
    if (rowcount < 0 or rowcount > max_rows) {
        return error.CassandraInvalidResult;
    }
    const rows = try alloc.alloc(Row, @intCast(rowcount));
    var built_rows: usize = 0;
    errdefer {
        for (rows[0..built_rows]) |row| {
            for (row.cells) |cell| {
                if (cell.data) |data| {
                    alloc.free(data);
                }
            }
            alloc.free(row.cells);
        }
        alloc.free(rows);
    }
    var r: usize = 0;
    while (r < rows.len) : (r += 1) {
        const cells = try alloc.alloc(Cell, columns.len);
        var built_cells: usize = 0;
        errdefer {
            for (cells[0..built_cells]) |cell| {
                if (cell.data) |data| {
                    alloc.free(data);
                }
            }
            alloc.free(cells);
        }
        var c: usize = 0;
        while (c < cells.len) : (c += 1) {
            const val = try cur.bytes();
            cells[c] = .{
                .type_id = columns[c].type_id,
                .data = if (val) |v| try alloc.dupe(u8, v) else null,
            };
            built_cells += 1;
        }
        rows[r] = .{ .cells = cells };
        built_rows += 1;
    }

    return QueryResult{ .allocator = alloc, .columns = columns, .rows = rows };
}

fn writeJsonString(list: *std.array_list.Managed(u8), alloc: std.mem.Allocator, s: []const u8) !void {
    try list.append('"');
    for (s) |c| {
        switch (c) {
            '"' => try list.appendSlice("\\\""),
            '\\' => try list.appendSlice("\\\\"),
            '\n' => try list.appendSlice("\\n"),
            '\r' => try list.appendSlice("\\r"),
            '\t' => try list.appendSlice("\\t"),
            else => {
                if (c < 0x20) {
                    const esc = try std.fmt.allocPrint(alloc, "\\u{x:0>4}", .{c});
                    defer alloc.free(esc);
                    try list.appendSlice(esc);
                } else {
                    try list.append(c);
                }
            },
        }
    }
    try list.append('"');
}

fn uuidHex(alloc: std.mem.Allocator, b: []const u8) ![]u8 {
    if (b.len != 16) {
        return error.CassandraInvalidResult;
    }
    const hex = "0123456789abcdef";
    var h: [32]u8 = undefined;
    for (b, 0..) |byte, idx| {
        h[2 * idx] = hex[(byte >> 4) & 0xf];
        h[2 * idx + 1] = hex[byte & 0xf];
    }
    const out = try alloc.alloc(u8, 36);
    @memcpy(out[0..8], h[0..8]);
    out[8] = '-';
    @memcpy(out[9..13], h[8..12]);
    out[13] = '-';
    @memcpy(out[14..18], h[12..16]);
    out[18] = '-';
    @memcpy(out[19..23], h[16..20]);
    out[23] = '-';
    @memcpy(out[24..36], h[20..32]);
    return out;
}

fn readInt(comptime T: type, b: []const u8) !T {
    if (b.len < @sizeOf(T)) {
        return error.CassandraInvalidResult;
    }
    return std.mem.readInt(T, b[0..@sizeOf(T)], .big);
}

fn writeValue(list: *std.array_list.Managed(u8), alloc: std.mem.Allocator, cell: Cell) !void {
    if (cell.data == null) {
        try list.appendSlice("null");
        return;
    }
    const b = cell.data.?;
    switch (cell.type_id) {
        1, 12 => try writeJsonString(list, alloc, b),
        9 => {
            const s = try std.fmt.allocPrint(alloc, "{d}", .{try readInt(i32, b)});
            defer alloc.free(s);
            try list.appendSlice(s);
        },
        2, 5 => {
            const s = try std.fmt.allocPrint(alloc, "{d}", .{try readInt(i64, b)});
            defer alloc.free(s);
            try list.appendSlice(s);
        },
        18 => {
            const s = try std.fmt.allocPrint(alloc, "{d}", .{try readInt(i16, b)});
            defer alloc.free(s);
            try list.appendSlice(s);
        },
        19 => {
            if (b.len == 0) {
                return error.CassandraInvalidResult;
            }
            const s = try std.fmt.allocPrint(alloc, "{d}", .{b[0]});
            defer alloc.free(s);
            try list.appendSlice(s);
        },
        4 => {
            if (b.len == 0) {
                return error.CassandraInvalidResult;
            }
            try list.appendSlice(if (b[0] == 0) "false" else "true");
        },
        7 => {
            const v = try readInt(u64, b);
            const s = try std.fmt.allocPrint(alloc, "{d}", .{@as(f64, @bitCast(v))});
            defer alloc.free(s);
            try list.appendSlice(s);
        },
        8 => {
            const v = try readInt(u32, b);
            const s = try std.fmt.allocPrint(alloc, "{d}", .{@as(f32, @bitCast(v))});
            defer alloc.free(s);
            try list.appendSlice(s);
        },
        11, 14 => {
            const hex = try uuidHex(alloc, b);
            defer alloc.free(hex);
            try writeJsonString(list, alloc, hex);
        },
        else => try writeJsonString(list, alloc, b),
    }
}

// ===================== Tests =====================

test "CQL primitives are encoded big-endian" {
    var list: std.array_list.Managed(u8) = .init(std.testing.allocator);
    defer list.deinit();
    try writeInt16(&list, 0x0102);
    try writeInt32(&list, 0x03040506);
    try writeString(&list, "hi");
    try writeLongString(&list, "ok");
    try writeBytes(&list, &.{ 0xaa, 0xbb });
    try std.testing.expectEqualSlices(
        u8,
        &.{ 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x00, 0x02, 'h', 'i', 0, 0, 0, 2, 'o', 'k', 0, 0, 0, 2, 0xaa, 0xbb },
        list.items,
    );
}

fn buildRowsBody(alloc: std.mem.Allocator, with_null: bool) ![]u8 {
    var body: std.array_list.Managed(u8) = .init(alloc);
    errdefer body.deinit();
    try writeInt32(&body, 2); // ROWS
    try writeInt32(&body, 0); // flags: per-column metadata
    try writeInt32(&body, 2); // two columns
    try writeString(&body, "ks");
    try writeString(&body, "t");
    try writeString(&body, "name");
    try writeInt16(&body, 12); // varchar
    try writeString(&body, "ks");
    try writeString(&body, "t");
    try writeString(&body, "age");
    try writeInt16(&body, 9); // int
    try writeInt32(&body, 1); // one row
    try writeInt32(&body, 3);
    try body.appendSlice("bob");
    if (with_null) {
        try writeInt32(&body, 0xffffffff); // CQL null bytes length
    } else {
        try writeInt32(&body, 4);
        try body.appendSlice(&.{ 0, 0, 0, 42 });
    }
    return body.toOwnedSlice();
}

test "parseResult decodes columns, cells and null values" {
    const body = try buildRowsBody(std.testing.allocator, true);
    defer std.testing.allocator.free(body);
    var result = try parseResult(std.testing.allocator, body);
    defer result.deinit();

    try std.testing.expectEqual(@as(usize, 2), result.columns.len);
    try std.testing.expectEqualStrings("name", result.columns[0].name);
    try std.testing.expectEqual(@as(i32, 12), result.columns[0].type_id);
    try std.testing.expectEqual(@as(usize, 1), result.rows.len);
    try std.testing.expectEqualStrings("bob", result.rows[0].cells[0].data.?);
    try std.testing.expect(result.rows[0].cells[1].data == null);
}

test "toJson renders typed cells and escapes strings" {
    const body = try buildRowsBody(std.testing.allocator, false);
    defer std.testing.allocator.free(body);
    var result = try parseResult(std.testing.allocator, body);
    defer result.deinit();
    const json = try result.toJson(std.testing.allocator);
    defer std.testing.allocator.free(json);
    try std.testing.expectEqualStrings("[{\"name\":\"bob\",\"age\":42}]", json);
}

test "non-ROWS results decode as empty results" {
    var body: std.array_list.Managed(u8) = .init(std.testing.allocator);
    defer body.deinit();
    try writeInt32(&body, 1); // VOID
    var result = try parseResult(std.testing.allocator, body.items);
    defer result.deinit();
    try std.testing.expectEqual(@as(usize, 0), result.rows.len);
    try std.testing.expectEqual(@as(usize, 0), result.columns.len);
}

test "truncated rows are rejected instead of reading past the body" {
    const body = try buildRowsBody(std.testing.allocator, false);
    defer std.testing.allocator.free(body);
    const truncated = body[0 .. body.len - 2];
    try std.testing.expectError(error.CassandraProtocolError, parseResult(std.testing.allocator, truncated));
}

test "uuidHex formats sixteen bytes as a canonical uuid" {
    const bytes = std.mem.zeroes([16]u8);
    const hex = try uuidHex(std.testing.allocator, &bytes);
    defer std.testing.allocator.free(hex);
    try std.testing.expectEqualStrings("00000000-0000-0000-0000-000000000000", hex);
}

test "cassandra live round-trip (set CASSANDRA_TEST=1 to run)" {
    if (std.testing.environ.getPosix("CASSANDRA_TEST")) |_| {} else return;
    const host = std.testing.environ.getPosix("CASSANDRA_HOST") orelse "127.0.0.1";
    const port = std.fmt.parseInt(u16, std.testing.environ.getPosix("CASSANDRA_PORT") orelse "9042", 10) catch 9042;
    const hostport = try std.fmt.allocPrint(std.testing.allocator, "{s}:{d}", .{ host, port });
    defer std.testing.allocator.free(hostport);

    // Connect without a keyspace: a fresh container has none, so the client
    // must not issue USE until this test creates it.
    var conn = try Connection.init(std.testing.allocator, .{
        .io = std.testing.io,
        .contact_points = hostport,
        .connect_retries = 1,
    });
    defer conn.deinit();

    var rv = conn.query("SELECT release_version FROM system.local") catch |e| {
        std.debug.print("cassandra not reachable at {s}, skipping live round-trip test: {any}\n", .{ hostport, e });
        return;
    };
    defer rv.deinit();
    try std.testing.expect(rv.rows.len >= 1);

    _ = try conn.query("CREATE KEYSPACE IF NOT EXISTS cassandra_zig_test WITH replication = {'class':'SimpleStrategy','replication_factor':1}");
    defer {
        _ = conn.query("DROP KEYSPACE IF EXISTS cassandra_zig_test") catch |e| {
            std.debug.print("live test cleanup failed: {any}\n", .{e});
        };
    }
    _ = try conn.query("CREATE TABLE IF NOT EXISTS cassandra_zig_test.users (id text primary key, data text)");
    _ = try conn.query("INSERT INTO cassandra_zig_test.users (id, data) VALUES ('alice', '{\"age\":30}')");

    var got = try conn.query("SELECT data FROM cassandra_zig_test.users WHERE id = 'alice'");
    defer got.deinit();
    try std.testing.expectEqual(@as(usize, 1), got.rows.len);
    try std.testing.expectEqualStrings("{\"age\":30}", got.rows[0].cells[0].data.?);
}

fn liveSelect(opts: Options, cql: []const u8) !QueryResult {
    var conn = try Connection.init(std.testing.allocator, opts);
    defer conn.deinit();
    const res = try conn.query(cql);
    try std.testing.expect(res.rows.len >= 1);
    return res;
}

test "cassandra native TLS round-trip (set CASSANDRA_TLS_TEST=1 to run)" {
    if (std.testing.environ.getPosix("CASSANDRA_TLS_TEST")) |_| {} else return;
    // run.sh stages certs outside the repo. Use the explicit env override to
    // point at mkcert's own CA with `$(mkcert -CAROOT)/rootCA.pem`.
    var ca_owned: ?[]u8 = null;
    const ca_path = if (std.testing.environ.getPosix("CASSANDRA_TLS_CA_PATH")) |p| p else blk: {
        const tmp = std.testing.environ.getPosix("TMPDIR") orelse "/tmp";
        ca_owned = try std.fmt.allocPrint(
            std.testing.allocator,
            "{s}/cassandra-tls/certs/rootCA.pem",
            .{tmp},
        );
        break :blk ca_owned.?;
    };
    defer {
        if (ca_owned) |p| {
            std.testing.allocator.free(p);
        }
    }
    const contact_points = std.testing.environ.getPosix("CASSANDRA_TLS_CONTACT_POINTS") orelse "127.0.0.1:9042";
    const server_name = std.testing.environ.getPosix("CASSANDRA_TLS_SERVER_NAME") orelse "localhost";

    var res = try liveSelect(.{
        .io = std.testing.io,
        .contact_points = contact_points,
        .connect_retries = 3,
        .tls_enabled = true,
        .tls_verify = true,
        .tls_ca_path = ca_path,
        .tls_server_name = server_name,
    }, "SELECT release_version FROM system.local");
    defer res.deinit();
    std.debug.print("cassandra native TLS version: {s}\n", .{res.rows[0].cells[0].data.?});
}

test "cassandra stunnel bridge round-trip (set CASSANDRA_STUNNEL_TEST=1 to run)" {
    if (std.testing.environ.getPosix("CASSANDRA_STUNNEL_TEST")) |_| {} else return;
    const contact_points = std.testing.environ.getPosix("CASSANDRA_STUNNEL_CONTACT_POINTS") orelse "127.0.0.1:9043";

    // The bridge terminates TLS; our client speaks plaintext to it.
    var res = try liveSelect(.{
        .io = std.testing.io,
        .contact_points = contact_points,
        .connect_retries = 3,
    }, "SELECT release_version FROM system.local");
    defer res.deinit();
    std.debug.print("cassandra stunnel version: {s}\n", .{res.rows[0].cells[0].data.?});
}
