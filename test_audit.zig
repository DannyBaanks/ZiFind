// Test entry point only. Simulate the ext4 flag in throwaway fixture homes.
// The installed executable always reads the actual kernel flag.
const std = @import("std");
const c = @import("database.zig").c;
pub fn testAppendFlag() bool {
    var buf: [4096]u8 = undefined;
    const dir = c.getcwd(&buf, buf.len) orelse return false;
    const current = std.mem.span(dir);
    for ([_][]const u8{ "/tmp/zifind-test-", "/tmp/zifind-ui-", "/tmp/zifind-log-" }) |prefix| {
        if (std.mem.startsWith(u8, current, prefix)) return true;
    }
    return false;
}
pub fn main(init: std.process.Init) !void {
    try @import("main.zig").main(init);
}
