const std = @import("std");

/// The example reads this file relative to its working directory. `zig build run`
/// sets that directory to the example package, so it works from any checkout.
pub const default_path = "configs/.env";
pub const path_var = "CASSANDRA_ENV_FILE";
const max_bytes = 1 << 20;

/// Load the example's `.env` file into `env_map`. Values already present in the
/// process environment win, so a shell override still beats the file. An
/// explicit path must exist; the default path is optional because the template
/// ships with every key commented out.
pub fn load(
    allocator: std.mem.Allocator,
    io: std.Io,
    env_map: *std.process.Environ.Map,
) !void {
    const explicit = env_map.get(path_var);
    const path = explicit orelse default_path;
    const content = std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(max_bytes)) catch |err| switch (err) {
        error.FileNotFound => {
            if (explicit != null) {
                return err;
            }
            return;
        },
        else => return err,
    };
    defer allocator.free(content);

    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |raw| {
        try parseLine(allocator, env_map, std.mem.trimEnd(u8, raw, "\r"));
    }
}

fn parseLine(allocator: std.mem.Allocator, env_map: *std.process.Environ.Map, raw: []const u8) !void {
    var line = std.mem.trimStart(u8, raw, " \t");
    if (std.mem.startsWith(u8, line, "export ")) {
        line = std.mem.trimStart(u8, line["export ".len..], " \t");
    }
    if (line.len == 0 or line[0] == '#') {
        return;
    }

    const eq = std.mem.indexOfScalar(u8, line, '=') orelse return error.InvalidEnvLine;
    const key = std.mem.trim(u8, line[0..eq], " \t");
    if (key.len == 0 or (!std.ascii.isAlphabetic(key[0]) and key[0] != '_')) {
        return error.InvalidEnvKey;
    }
    for (key[1..]) |c| {
        if (!std.ascii.isAlphanumeric(c) and c != '_' and c != '.') {
            return error.InvalidEnvKey;
        }
    }
    if (env_map.contains(key)) {
        return;
    }

    var value: std.ArrayList(u8) = .empty;
    defer value.deinit(allocator);
    try appendValue(allocator, &value, std.mem.trimStart(u8, line[eq + 1 ..], " \t"));
    // Environ.Map copies both the key and the value, so the temporary buffer
    // can go out of scope after this call.
    try env_map.put(key, value.items);
}

fn appendValue(allocator: std.mem.Allocator, value: *std.ArrayList(u8), raw: []const u8) !void {
    if (raw.len > 0 and (raw[0] == '\'' or raw[0] == '"')) {
        const quote = raw[0];
        var i: usize = 1;
        var closed = false;
        while (i < raw.len) : (i += 1) {
            const c = raw[i];
            if (c == quote) {
                closed = true;
                i += 1;
                break;
            }
            if (quote == '"' and c == '\\') {
                i += 1;
                if (i >= raw.len) {
                    return error.InvalidEnvValue;
                }
                switch (raw[i]) {
                    'n' => try value.append(allocator, '\n'),
                    'r' => try value.append(allocator, '\r'),
                    't' => try value.append(allocator, '\t'),
                    '\\', '"', '\'', '$', ' ' => try value.append(allocator, raw[i]),
                    else => return error.InvalidEnvValue,
                }
                continue;
            }
            try value.append(allocator, c);
        }
        if (!closed) {
            return error.InvalidEnvValue;
        }
        const tail = std.mem.trimStart(u8, raw[i..], " \t");
        if (tail.len > 0 and tail[0] != '#') {
            return error.InvalidEnvValue;
        }
        return;
    }

    var end = raw.len;
    for (raw, 0..) |c, i| {
        if (c == '#' and i > 0 and (raw[i - 1] == ' ' or raw[i - 1] == '\t')) {
            end = i;
            break;
        }
    }
    try value.appendSlice(allocator, std.mem.trimEnd(u8, raw[0..end], " \t"));
}

test "dotenv parses comments, quotes, export and inline values" {
    const allocator = std.testing.allocator;
    var map = std.process.Environ.Map.init(allocator);
    defer map.deinit();

    const text =
        \\# a comment
        \\
        \\export CASSANDRA_CONTACT_POINTS=127.0.0.1:9042
        \\CASSANDRA_QUERY="SELECT release_version FROM system.local"
        \\CASSANDRA_TODO=1 # run the todo cycle
        \\EMPTY=
    ;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        try parseLine(allocator, &map, line);
    }

    try std.testing.expectEqualStrings("127.0.0.1:9042", map.get("CASSANDRA_CONTACT_POINTS").?);
    try std.testing.expectEqualStrings("SELECT release_version FROM system.local", map.get("CASSANDRA_QUERY").?);
    try std.testing.expectEqualStrings("1", map.get("CASSANDRA_TODO").?);
    try std.testing.expectEqualStrings("", map.get("EMPTY").?);
}

test "dotenv keeps the process environment over file values" {
    const allocator = std.testing.allocator;
    var map = std.process.Environ.Map.init(allocator);
    defer map.deinit();
    try map.put("CASSANDRA_USER", "shell-user");

    try parseLine(allocator, &map, "CASSANDRA_USER=file-user");
    try parseLine(allocator, &map, "CASSANDRA_PASSWORD=file-pass");

    try std.testing.expectEqualStrings("shell-user", map.get("CASSANDRA_USER").?);
    try std.testing.expectEqualStrings("file-pass", map.get("CASSANDRA_PASSWORD").?);
}

test "dotenv reports an explicit file that is missing" {
    const allocator = std.testing.allocator;
    var map = std.process.Environ.Map.init(allocator);
    defer map.deinit();
    try map.put(path_var, "./configs/.env.missing-test-file");

    try std.testing.expectError(error.FileNotFound, load(allocator, std.testing.io, &map));
}
