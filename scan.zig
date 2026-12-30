const std = @import("std");
const db = @import("database.zig");
const c = db.c;
const Z = db.Z;
const eq = std.mem.eql;
const alloc = std.heap.c_allocator;

pub fn openPath(path: Z, flags: u64) c_int {
    const how = c.struct_open_how{ .flags = flags | c.O_CLOEXEC, .resolve = c.RESOLVE_NO_SYMLINKS };
    return @intCast(c.syscall(@as(c_long, c.SYS_openat2), @as(c_long, c.AT_FDCWD), path.ptr, &how, @as(usize, @sizeOf(c.struct_open_how))));
}
pub fn kind(mode: c.mode_t) Z {
    return switch (mode & c.S_IFMT) {
        c.S_IFREG => "file",
        c.S_IFDIR => "dir",
        c.S_IFLNK => "link",
        else => "other",
    };
}
fn nanos(t: c.struct_timespec) i64 {
    return t.tv_sec *| std.time.ns_per_s +| t.tv_nsec;
}
fn gap(path: Z, reason: Z) !void {
    try db.update("INSERT OR REPLACE INTO gaps VALUES(?,?)", .{ path, reason });
}
const Ancestor = struct {
    dev: u64,
    ino: u64,
    prev: ?*const Ancestor,
};

pub const Index = struct {
    home: Z,
    exclusions: []const [*:0]const u8,
    notify: c_int = -1,
    records: usize = 0,
    // Share the per-user inotify quota with editors and desktop apps.
    // Keep room for top-level directories even in a very large HOME.
    watched: usize = 0,
    entry: db.Stmt,
    directory: db.Stmt,
    const watch_budget = 131072;

    fn skip(self: *Index, parent: Z, name: Z) bool {
        return eq(u8, parent, self.home) and eq(u8, name, ".zifind");
    }
    fn excluded(self: *Index, name: Z) bool {
        for (self.exclusions) |raw| {
            if (eq(u8, name, std.mem.span(raw))) return true;
        }
        return false;
    }
    fn record(self: *Index, id: i64, name: Z, st: c.struct_stat) !void {
        if (self.records % 16384 == 0) try reserve();
        self.records += 1;
        try self.entry.run(.{ id, name, kind(st.st_mode), @as(i64, @bitCast(st.st_dev)), @as(i64, @bitCast(st.st_ino)), st.st_size, nanos(st.st_mtim), nanos(st.st_ctim) });
    }

    fn scan(self: *Index, path: Z, ancestors: ?*const Ancestor) anyerror!void {
        const fd = openPath(path, c.O_RDONLY | c.O_DIRECTORY);
        if (fd < 0) return gap(path, "open");
        const dir = c.fdopendir(fd) orelse {
            _ = c.close(fd);
            return gap(path, "fdopendir");
        };
        defer _ = c.closedir(dir);
        var st: c.struct_stat = undefined;
        if (c.fstat(fd, &st) != 0) return gap(path, "stat");
        const here = Ancestor{ .dev = st.st_dev, .ino = st.st_ino, .prev = ancestors };
        var cursor = ancestors;
        while (cursor) |a| : (cursor = a.prev) {
            if (here.dev == a.dev and here.ino == a.ino) return gap(path, "cycle");
        }
        var wd: c_int = -1;
        const shallow = ancestors == null or ancestors.?.prev == null;
        if (self.notify >= 0 and self.watched < (if (shallow) @as(usize, watch_budget) else watch_budget - 2048)) {
            var buf: [64]u8 = undefined;
            const proc = try std.fmt.bufPrintSentinel(&buf, "/proc/self/fd/{d}", .{fd}, 0);
            wd = c.inotify_add_watch(self.notify, proc.ptr, c.IN_CREATE | c.IN_DELETE | c.IN_MOVED_FROM | c.IN_MOVED_TO | c.IN_ATTRIB | c.IN_CLOSE_WRITE | c.IN_DELETE_SELF | c.IN_MOVE_SELF | c.IN_ONLYDIR);
            if (wd >= 0) self.watched += 1;
        }
        try self.directory.bind(.{ path, wd });
        if (!try self.directory.row()) return error.DirectoryInsert;
        const id = self.directory.int(0);
        if (try self.directory.row()) return error.DirectoryInsert;
        while (true) {
            c.__errno_location().* = 0;
            const ent = c.readdir(dir) orelse {
                if (c.__errno_location().* != 0) try gap(path, "readdir");
                break;
            };
            const name = std.mem.span(@as([*:0]const u8, @ptrCast(&ent.*.d_name)));
            if (eq(u8, name, ".") or eq(u8, name, "..") or self.skip(path, name)) continue;
            const ok = c.fstatat(fd, name.ptr, &st, c.AT_SYMLINK_NOFOLLOW) == 0;
            if (ok and (st.st_mode & c.S_IFMT) != c.S_IFDIR) {
                try self.record(id, name, st);
                continue;
            }
            const child = try std.fmt.allocPrintSentinel(alloc, "{s}/{s}", .{ path, name }, 0);
            defer alloc.free(child);
            if (!ok) {
                try gap(child, "stat");
            } else if (self.excluded(name)) {
                try gap(child, "excluded");
            } else {
                try self.record(id, name, st);
                try self.scan(child, &here);
            }
        }
    }

    pub fn rebuild(self: *Index, watch: bool, overflow: bool) !void {
        if (self.notify >= 0) _ = c.close(self.notify);
        self.watched = 0;
        self.notify = if (watch) c.inotify_init1(c.IN_CLOEXEC | c.IN_NONBLOCK) else -1;
        try db.update("UPDATE state SET dirty=1,overflows=overflows+?", .{@intFromBool(overflow)});
        try db.exec("BEGIN IMMEDIATE; DROP INDEX IF EXISTS by_name; DELETE FROM entries; DELETE FROM dirs; DELETE FROM gaps;");
        errdefer db.exec("ROLLBACK") catch {};
        try self.scan(self.home, null);
        try reserve();
        try db.exec("CREATE INDEX by_name ON entries(name); UPDATE state SET dirty=0,scanned=unixepoch(); COMMIT;");
        std.debug.print("indexado {d} entradas, {d} omisiones\n", .{ try db.scalar("SELECT count(*) FROM entries"), try db.scalar("SELECT count(*) FROM gaps") });
    }

    // Reconcile against the current object, never replay a presumed rename.
    // Paths below a replaced directory sort in [path+'/', path+'0').
    fn refresh(self: *Index, wd: c_int, name: Z) !void {
        const lookup = try db.prepare("SELECT id,path FROM dirs WHERE wd=? AND wd>=0");
        defer lookup.free();
        try lookup.bind(.{wd});
        if (!try lookup.row()) return;
        const parent = try alloc.dupeZ(u8, lookup.text(1));
        defer alloc.free(parent);
        const id = lookup.int(0);
        if (try lookup.row()) return error.AmbiguousWatch;
        if (self.skip(parent, name)) return;
        const path = try std.fmt.allocPrintSentinel(alloc, "{s}/{s}", .{ parent, name }, 0);
        defer alloc.free(path);
        try db.update("DELETE FROM entries WHERE parent=? AND name=?", .{ id, name });
        const watches = try db.prepare("SELECT wd FROM dirs WHERE (path=?1 OR (path>=?1||'/' AND path<?1||'0')) AND wd>=0");
        defer watches.free();
        try watches.bind(.{path});
        while (try watches.row()) {
            _ = c.inotify_rm_watch(self.notify, @intCast(watches.int(0)));
            self.watched -|= 1;
        }
        inline for (.{ "dirs", "gaps" }) |table| {
            try db.update("DELETE FROM " ++ table ++ " WHERE path=?1 OR (path>=?1||'/' AND path<?1||'0')", .{path});
        }
        const fd = openPath(path, c.O_PATH | c.O_NOFOLLOW);
        if (fd < 0) {
            if (c.__errno_location().* != c.ENOENT) try gap(path, "stat");
            return;
        }
        defer _ = c.close(fd);
        var st: c.struct_stat = undefined;
        if (c.fstat(fd, &st) != 0) return gap(path, "stat");
        const is_dir = (st.st_mode & c.S_IFMT) == c.S_IFDIR;
        if (is_dir and self.excluded(name)) return gap(path, "excluded");
        try self.record(id, name, st);
        if (is_dir) try self.scan(path, null);
    }

    fn batch(self: *Index) !bool {
        var buf: [65536]u8 align(8) = undefined;
        const len = c.read(self.notify, &buf, buf.len);
        if (len < 0 and c.__errno_location().* == c.EAGAIN) return false;
        if (len <= 0) return error.WatcherRead;
        try db.exec("BEGIN IMMEDIATE");
        errdefer db.exec("ROLLBACK") catch {};
        var pos: usize = 0;
        while (pos < len) {
            const ev: *const c.struct_inotify_event = @ptrCast(@alignCast(&buf[pos]));
            pos += @sizeOf(c.struct_inotify_event);
            if (ev.mask & (c.IN_Q_OVERFLOW | c.IN_UNMOUNT) != 0) {
                try db.exec("ROLLBACK");
                return true;
            }
            if (ev.len != 0) {
                const name = std.mem.span(@as([*:0]const u8, @ptrCast(&buf[pos])));
                try self.refresh(ev.wd, name);
            } else if (ev.mask & (c.IN_IGNORED | c.IN_DELETE_SELF) != 0) {
                // MOVE_SELF may arrive after the new parent has registered the same inode.
                try db.update("UPDATE dirs SET wd=-1 WHERE wd=?", .{ev.wd});
            } else if (ev.mask & c.IN_MOVE_SELF != 0) {
                try db.update("UPDATE dirs SET wd=-1 WHERE wd=? AND path=?", .{ ev.wd, self.home });
            }
            pos += ev.len;
        }
        try db.exec("COMMIT");
        return false;
    }

    pub fn serve(self: *Index, interval: i64) !void {
        var last_loss: ?i64 = null;
        while (true) {
            const until = try now() + interval;
            while (try now() < until) {
                var p = c.struct_pollfd{ .fd = self.notify, .events = c.POLLIN };
                const rc = c.poll(&p, 1, 1000);
                if (rc < 0) return error.WatcherPoll;
                if (rc == 0) continue;
                const lost = self.batch() catch |err| switch (err) {
                    error.AmbiguousWatch => true,
                    else => return err,
                };
                if (lost) {
                    std.debug.print("eventos perdidos, reconciliando HOME\n", .{});
                    const detected = try now();
                    if (last_loss) |last| {
                        if (detected - last < 60) {
                            try db.exec("UPDATE state SET dirty=1");
                            _ = c.sleep(@intCast(60 - (detected - last)));
                        }
                    }
                    last_loss = try now();
                    try self.rebuild(true, true);
                    break;
                }
            } else {
                try self.rebuild(true, false);
            }
        }
    }
};
fn now() !i64 {
    var t: c.struct_timespec = undefined;
    if (c.clock_gettime(c.CLOCK_MONOTONIC, &t) != 0) return error.Clock;
    return t.tv_sec;
}

// Leave headroom for the OS and the final sort. Concurrent writers and
// SQLite temporary files can still consume space between samples.
fn reserve() !void {
    var fs: c.struct_statvfs = undefined;
    if (c.statvfs(".zifind", &fs) != 0 or fs.f_bavail *| fs.f_frsize < 2 * 1024 * 1024 * 1024) return error.LowDiskSpace;
}
