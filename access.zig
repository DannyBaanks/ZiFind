// Application-level privacy gate. It is not an access-control boundary
// against a process that can already read the same user's SQLite database.
const std = @import("std");
const c = @import("database.zig").c;
const audit = @import("audit.zig");
const linux = std.os.linux;
const session = ".zifind/access";
const second = std.time.ns_per_s;

fn now() !i64 {
    var t: c.struct_timespec = undefined;
    if (c.clock_gettime(c.CLOCK_BOOTTIME, &t) != 0) return error.Clock;
    return t.tv_sec * second + t.tv_nsec;
}

fn boot() ![36]u8 {
    var id: [36]u8 = undefined;
    const fd = c.open("/proc/sys/kernel/random/boot_id", @as(c_int, c.O_RDONLY | c.O_CLOEXEC));
    if (fd < 0) return error.BootId;
    defer _ = c.close(fd);
    if (c.read(fd, &id, id.len) != id.len) return error.BootId;
    return id;
}

fn openSession(write: bool) !c_int {
    const flags: c_int = if (write) c.O_WRONLY | c.O_CREAT else c.O_RDONLY;
    const fd = c.open(session, flags | c.O_CLOEXEC | c.O_NOFOLLOW | c.O_NONBLOCK, @as(c_uint, 0o600));
    if (fd < 0) {
        if (!write and c.__errno_location().* == c.ENOENT) return -1;
        return error.SessionFile;
    }
    errdefer _ = c.close(fd);
    var st: c.struct_stat = undefined;
    if (c.fstat(fd, &st) != 0 or st.st_uid != c.geteuid() or st.st_nlink != 1 or (st.st_mode & (c.S_IFMT | 0o077)) != c.S_IFREG) return error.UnsafeSession;
    return fd;
}

fn save(expiry: i64) !void {
    const fd = try openSession(true);
    defer _ = c.close(fd);
    if (c.flock(fd, c.LOCK_EX) != 0) return error.SessionFile;
    var buf: [80]u8 = undefined;
    const data = try std.fmt.bufPrint(&buf, "{s} {d}", .{ try boot(), expiry });
    if (c.ftruncate(fd, 0) != 0 or c.write(fd, data.ptr, data.len) != data.len) return error.SessionFile;
}

fn deadline() !i64 {
    const fd = try openSession(false);
    if (fd < 0) return 0;
    defer _ = c.close(fd);
    if (c.flock(fd, c.LOCK_SH) != 0) return error.SessionFile;
    var buf: [80]u8 = undefined;
    const len = c.read(fd, &buf, buf.len);
    if (len <= 37 or len >= buf.len or buf[36] != ' ' or !std.mem.eql(u8, buf[0..36], &try boot())) return 0;
    const end = std.fmt.parseInt(i64, buf[37..@intCast(len)], 10) catch return 0;
    const stamp = try now();
    if (end <= stamp) return 0;
    return end;
}

pub fn lock() !void {
    try save(0);
    std.debug.print("ZiFind bloqueado.\n", .{});
}

fn duration(text: []const u8) !i64 {
    if (text.len < 2) return error.InvalidDuration;
    const scale: i64 = switch (std.ascii.toLower(text[text.len - 1])) {
        's' => 1,
        'm' => 60,
        'h' => 3600,
        'd' => 86400,
        else => return error.InvalidDuration,
    };
    const digits = text[0 .. text.len - 1];
    for (digits) |b| if (!std.ascii.isDigit(b)) return error.InvalidDuration;
    const value = std.fmt.parseInt(i64, digits, 10) catch return error.InvalidDuration;
    if (value == 0) return error.InvalidDuration;
    return std.math.mul(i64, value, scale * second) catch return error.InvalidDuration;
}

fn ask(buf: []u8) ![]const u8 {
    std.debug.print("¿Cuánto tiempo? Usa s, m, h o d (ej. 45m, 3h, 2d) ", .{});
    var len: usize = 0;
    while (len < buf.len) : (len += 1) {
        if (c.read(0, &buf[len], 1) != 1) return error.Cancelled;
        if (buf[len] == '\n') return std.mem.trim(u8, buf[0..len], " \t\r");
    }
    return error.InvalidDuration;
}

fn validate() !void {
    // First use protects only the fixed private file. Later activations
    // merely validate. No search term or user-selected path reaches sudo.
    const setup = try audit.needsSetup();
    if (setup) std.debug.print("Primera activación: sudo aplicará chattr +a a ~/.zifind/searches.jsonl. Se guardarán las consultas.\n", .{});
    const child = c.fork();
    if (child < 0) return error.AuthenticationFailed;
    if (child == 0) {
        const plain = [_:null]?[*:0]const u8{ "sudo", "-k", "-v" };
        const protect = [_:null]?[*:0]const u8{ "sudo", "-k", "--", "/usr/bin/chattr", "+a", audit.path };
        if (setup) {
            _ = c.execv("/usr/bin/sudo", @ptrCast(&protect));
        } else {
            _ = c.execv("/usr/bin/sudo", @ptrCast(&plain));
        }
        c._exit(127);
    }
    var child_status: u32 = 0;
    while (true) {
        const rc = linux.waitpid(child, &child_status, 0);
        if (linux.errno(rc) == .INTR) continue;
        if (rc != @as(usize, @intCast(child)) or child_status != 0) return error.AuthenticationFailed;
        break;
    }
}

pub fn unlock(requested: ?[]const u8) !void {
    if (requested) |text| _ = try duration(text);
    if (c.isatty(0) == 0 or c.isatty(2) == 0) return blocked();
    var buf: [64]u8 = undefined;
    const text = requested orelse try ask(&buf);
    const delta = try duration(text);
    _ = std.math.add(i64, try now(), delta) catch return error.InvalidDuration;
    try validate();
    try audit.confirmSetup();
    const end = std.math.add(i64, try now(), delta) catch return error.InvalidDuration;
    try save(end);
    std.debug.print("ZiFind activo durante {s}. Usa zifind off para bloquear antes.\n", .{text});
}

fn blocked() error{Locked} {
    std.debug.print("ZiFind bloqueado. Ejecuta zifind on en tu terminal.\n", .{});
    return error.Locked;
}

pub fn status() !void {
    const remaining = (try deadline()) - (try now());
    if (remaining <= 0) {
        std.debug.print("ZiFind bloqueado.\n", .{});
        return;
    }
    const secs = std.math.divCeil(i64, remaining, second) catch unreachable;
    std.debug.print("ZiFind activo. Quedan {d} h {d} min {d} s.\n", .{ @divTrunc(secs, 3600), @mod(@divTrunc(secs, 60), 60), @mod(secs, 60) });
}

var issued: i64 = 0;
pub fn require() !void {
    issued = try deadline();
    if (issued == 0) return blocked();
}

pub fn check() !void {
    if (issued == 0 or try deadline() != issued) return error.SessionExpired;
}

test "explicit positive durations and overflow" {
    const t = std.testing;
    try t.expectEqual(15 * 60 * second, try duration("15m"));
    try t.expectEqual(8 * 3600 * second, try duration("8H"));
    try t.expectEqual(97 * 3600 * second, try duration("97h"));
    try t.expectEqual(4 * 86400 * second, try duration("4d"));
    try t.expectEqual(second, try duration("1s"));
    for ([_][]const u8{ "", "0m", "m", "-1h", "1", "7w", "1.5h", "9999999999999999999d" }) |bad| try t.expectError(error.InvalidDuration, duration(bad));
}

test "round trip private state, no refresh and immediate lock" {
    const t = std.testing;
    const cwd = c.open(".", @as(c_int, c.O_DIRECTORY | c.O_RDONLY | c.O_CLOEXEC));
    if (cwd < 0) return error.TestDirectory;
    defer _ = c.close(cwd);
    var path = "/tmp/zifind-access-XXXXXX".*;
    const dir = c.mkdtemp(&path) orelse return error.TestDirectory;
    if (c.chdir(dir) != 0) return error.TestDirectory;
    defer _ = c.fchdir(cwd);
    if (c.mkdir(".zifind", 0o700) != 0) return error.TestDirectory;
    try t.expectEqual(0, try deadline());
    const end = try now() + try duration("35h");
    try save(end);
    try require();
    try check();
    try t.expectEqual(end, try deadline());
    try save(0);
    try t.expectError(error.SessionExpired, check());
    try save(try now() - 1);
    try t.expectEqual(0, try deadline());
}
