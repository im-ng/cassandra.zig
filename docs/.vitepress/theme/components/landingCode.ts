// Code preview for the home landing. It shows the real import name and API.

const lines = [
  'const std = @import("std");',
  'const cassandra = @import("cassandra");',
  '',
  'pub fn main(init: std.process.Init) !void {',
  '    var client = try cassandra.Cassandra.create(init.gpa, .{',
  '        .io = init.io,',
  '        .contact_points = "127.0.0.1:9042",',
  '    });',
  '    defer client.deinit();',
  '}',
];

export const landingCodeHtml =
  '<pre class="shiki shiki-themes catppuccin-latte catppuccin-mocha" tabindex="0"><code>' +
  lines.join("\n") +
  '</code></pre>';
