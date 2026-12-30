// Linux ABI for descriptor-relative filesystem access and event delivery.
// Use the distro SQLite ABI for transactional persistence, crash recovery
// and concurrent snapshots. One connection per process, batched updates.
const std = @import("std");
pub const c = @cImport({
    @cUndef("_FORTIFY_SOURCE"); // glibc inline diagnostics cannot be translated by Zig 0.16.
    @cDefine("_GNU_SOURCE", "1");
    @cInclude("sqlite3.h");
    @cInclude("dirent.h");
    @cInclude("sys/inotify.h");
    @cInclude("sys/stat.h");
    @cInclude("sys/statvfs.h");
    @cInclude("sys/file.h");
    @cInclude("sys/syscall.h");
    @cInclude("linux/openat2.h");
    @cInclude("poll.h");
    @cInclude("unistd.h");
    @cInclude("errno.h");
    @cInclude("time.h");
    @cInclude("stdlib.h");
    @cInclude("stdio.h");
});

pub const Z = [:0]const u8;
var db: ?*c.sqlite3 = null;
fn check(rc: c_int) !void {
    if (rc == c.SQLITE_OK) return;
    std.debug.print("SQLite: {s}\n", .{c.sqlite3_errmsg(db)});
    return error.Database;
}
pub fn open(writer: bool) !void {
    const flags: c_int = if (writer) c.SQLITE_OPEN_READWRITE | c.SQLITE_OPEN_CREATE else c.SQLITE_OPEN_READONLY;
    try check(c.sqlite3_open_v2(".zifind/index.sqlite", &db, flags | c.SQLITE_OPEN_NOFOLLOW, null));
    errdefer close();
    try check(c.sqlite3_busy_timeout(db, 3000));
    if (!writer) return;
    try exec(
        \\PRAGMA journal_mode=WAL;
        \\PRAGMA foreign_keys=ON;
        \\PRAGMA cache_size=-65536;
        \\CREATE TABLE IF NOT EXISTS dirs(id INTEGER PRIMARY KEY, path TEXT UNIQUE, wd INTEGER);
        \\CREATE INDEX IF NOT EXISTS watches ON dirs(wd);
        \\CREATE TABLE IF NOT EXISTS entries(
        \\ parent INTEGER REFERENCES dirs(id) ON DELETE CASCADE, name TEXT,
        \\ kind TEXT, dev INTEGER, ino INTEGER, size INTEGER, mtime_ns INTEGER, ctime_ns INTEGER,
        \\ PRIMARY KEY(parent,name)) WITHOUT ROWID;
        \\CREATE TABLE IF NOT EXISTS gaps(path TEXT PRIMARY KEY, reason TEXT);
        \\CREATE TABLE IF NOT EXISTS state(dirty INTEGER, scanned INTEGER, overflows INTEGER);
        \\INSERT INTO state SELECT 1,0,0 WHERE NOT EXISTS (SELECT 1 FROM state);
    );
}
pub fn close() void {
    _ = c.sqlite3_close(db);
}
pub fn exec(sql: Z) !void {
    try check(c.sqlite3_exec(db, sql.ptr, null, null, null));
}
pub fn prepare(sql: Z) !Stmt {
    var s: Stmt = .{ .ptr = null };
    try check(c.sqlite3_prepare_v2(db, sql.ptr, -1, &s.ptr, null));
    return s;
}
pub const Stmt = struct {
    ptr: ?*c.sqlite3_stmt,
    pub fn free(s: Stmt) void {
        _ = c.sqlite3_finalize(s.ptr);
    }
    pub fn bind(s: Stmt, args: anytype) !void {
        try check(c.sqlite3_reset(s.ptr));
        inline for (args, 1..) |val, i| {
            if (@typeInfo(@TypeOf(val)) == .int or @typeInfo(@TypeOf(val)) == .comptime_int) {
                try check(c.sqlite3_bind_int64(s.ptr, i, @intCast(val)));
            } else {
                const str: []const u8 = val;
                // Copy before the caller reuses directory-entry or path buffers.
                try check(c.sqlite3_bind_text(s.ptr, i, str.ptr, @intCast(str.len), c.SQLITE_TRANSIENT));
            }
        }
    }
    pub fn row(s: Stmt) !bool {
        const rc = c.sqlite3_step(s.ptr);
        if (rc == c.SQLITE_ROW) return true;
        if (rc != c.SQLITE_DONE) try check(rc);
        return false;
    }
    pub fn text(s: Stmt, i: c_int) Z {
        return std.mem.span(@as([*:0]const u8, c.sqlite3_column_text(s.ptr, i)));
    }
    pub fn int(s: Stmt, i: c_int) i64 {
        return c.sqlite3_column_int64(s.ptr, i);
    }
    pub fn run(s: Stmt, args: anytype) !void {
        try s.bind(args);
        if (try s.row()) return error.UnexpectedRow;
    }
};
pub fn update(sql: Z, args: anytype) !void {
    const stmt = try prepare(sql);
    defer stmt.free();
    try stmt.run(args);
}
pub fn scalar(sql: Z) !i64 {
    const stmt = try prepare(sql);
    defer stmt.free();
    if (!try stmt.row()) return error.MissingRow;
    return stmt.int(0);
}
