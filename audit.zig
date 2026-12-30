// One durable JSON line per logical search, before any query runs.
// The Linux inode flag, not O_APPEND alone, prevents truncation and unlink.
const std = @import("std");
const linux = std.os.linux;
const db = @import("database.zig");
const c = db.c;
const access = @import("access.zig");
const alloc = std.heap.c_allocator;
pub const path = ".zifind/searches.jsonl";
const fixture = @hasDecl(@import("root"), "testAppendFlag");

fn open(flags: c_int) !c_int {
    const fd = c.open(path, flags | c.O_NOFOLLOW | c.O_CLOEXEC | c.O_NONBLOCK, @as(c_uint, 0o600));
    if (fd < 0) return error.AuditUnavailable;
    errdefer _ = c.close(fd);
    var st: c.struct_stat = undefined;
    if (c.fstat(fd, &st) != 0 or st.st_nlink != 1 or st.st_uid != c.geteuid() or st.st_mode & (c.S_IFMT | 0o7777) != c.S_IFREG | 0o600) return error.UnsafeAuditFile;
    return fd;
}

fn protected(fd: c_int) !bool {
    // Linux FS_IOC_GETFLAGS uses sizeof(long) in the ioctl number.
    const get_flags = linux.IOCTL.IOR('f', 1, c_long);
    var flags: c_int = 0;
    if (linux.ioctl(fd, get_flags, @intFromPtr(&flags)) != 0) return error.AuditUnsupported;
    if (fixture) return @import("root").testAppendFlag();
    return flags & 0x20 != 0; // FS_APPEND_FL
}

pub fn needsSetup() !bool {
    // Only activation may create a missing log. Never truncate an existing one.
    const fd = try open(c.O_RDONLY | c.O_CREAT);
    defer _ = c.close(fd);
    if (try protected(fd)) return false;
    var st: c.struct_stat = undefined;
    if (c.fstat(fd, &st) != 0 or st.st_size != 0) return error.AuditProtectionLost;
    return true;
}

fn verified(flags: c_int) !c_int {
    const fd = try open(flags);
    errdefer _ = c.close(fd);
    if (!try protected(fd)) return error.AuditProtectionLost;
    return fd;
}

pub fn confirmSetup() !void {
    const fd = try verified(c.O_WRONLY | c.O_APPEND);
    defer _ = c.close(fd);
    const parent = c.open(".zifind", @as(c_int, c.O_DIRECTORY | c.O_NOFOLLOW | c.O_CLOEXEC | c.O_RDONLY));
    if (parent < 0) return error.AuditUnavailable;
    defer _ = c.close(parent);
    if (c.fsync(fd) != 0 or c.fsync(parent) != 0) return error.AuditSync;
}

pub fn record(term: []const u8, filter: anytype, interactive: bool, exact: bool) !void {
    try access.check();
    const fd = try verified(c.O_APPEND | c.O_WRONLY);
    defer _ = c.close(fd);
    if (c.flock(fd, c.LOCK_EX | c.LOCK_NB) != 0) return error.AuditBusy;
    var stamp: c.struct_timespec = undefined;
    var utc: c.struct_tm = undefined;
    var date: [32]u8 = undefined;
    if (c.clock_gettime(c.CLOCK_REALTIME, &stamp) != 0 or c.gmtime_r(&stamp.tv_sec, &utc) == null) return error.Clock;
    const n = c.strftime(&date, date.len, "%Y-%m-%dT%H:%M:%S", &utc);
    if (n == 0) return error.Clock;
    const timestamp = try std.fmt.bufPrint(date[n..], ".{d:0>3}Z", .{@as(u32, @intCast(@divTrunc(stamp.tv_nsec, 1000000)))});
    const line = try std.json.Stringify.valueAlloc(alloc, .{
        .utc = @as([]const u8, date[0 .. n + timestamp.len]),
        .uid = c.geteuid(),
        .source = if (interactive) @as([]const u8, "tui") else "cli",
        .mode = if (exact) @as([]const u8, "exact") else if (interactive) "exact+contains" else "contains",
        .query = term,
        .kind = @as([]const u8, if (filter.kind.len == 0 and filter.extensions.len != 0) "file" else filter.kind),
        .extensions = filter.extensions,
    }, .{});
    defer alloc.free(line);
    const bytes = try std.mem.concat(alloc, u8, &.{ line, "\n" });
    defer alloc.free(bytes);
    if (c.write(fd, bytes.ptr, bytes.len) != bytes.len) return error.AuditWrite;
    if (c.fdatasync(fd) != 0) return error.AuditSync;
    try access.check();
}

pub fn history() !void {
    const fd = try verified(c.O_RDONLY);
    defer _ = c.close(fd);
    var st: c.struct_stat = undefined;
    if (c.fstat(fd, &st) != 0) return error.AuditUnavailable;
    var left = st.st_size;
    var buf: [8192]u8 = undefined;
    while (left > 0) {
        try access.check();
        const n = c.read(fd, &buf, @intCast(@min(left, buf.len)));
        if (n <= 0) return error.AuditRead;
        const chunk = buf[0..@intCast(n)];
        // A same-account process can append arbitrary bytes. Do not let it
        // inject terminal control sequences into the history viewer.
        for (chunk) |*b| if ((b.* < 32 and b.* != '\n') or b.* == 127) {
            b.* = '?';
        };
        if (c.fwrite(chunk.ptr, 1, chunk.len, c.stdout) != chunk.len) return error.Output;
        left -= n;
    }
}
