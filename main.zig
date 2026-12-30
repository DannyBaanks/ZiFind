const std = @import("std");
const audit = @import("audit.zig");
const access = @import("access.zig");
const tui = @import("tui.zig");
const db = @import("database.zig");
const scan = @import("scan.zig");
const c = db.c;
const Z = db.Z;
const eq = std.mem.eql;
const alloc = std.heap.c_allocator;
const usage =
    \\zifind DURACIÓN on | on | off | --lock | --session
    \\       Elige el tiempo en s, m, h o d. Ej. zifind 45m on
    \\zifind -i [TEXTO] [-EXT ...] [--type file|dir|link|other]
    \\       ↑↓ elegir · Enter mostrar en Archivos · Esc cancelar
    \\zifind NOMBRE | --contains TEXTO | --exact NOMBRE
    \\       [-EXT ...]  Ej. zifind -i naranja -mp4 -mkv
    \\       [--type file|dir|link|other] [--details] [--null]
    \\zifind --index [--exclude CARPETA]...
    \\zifind --watch [--interval SEGUNDOS] [--exclude CARPETA]...
    \\zifind --status | --history
    \\Todo HOME, incluidos ocultos. --exclude compara nombres de directorio.
;

fn printPath(path: Z, nul: bool) void {
    if (nul) {
        _ = c.fwrite(path.ptr, 1, path.len, c.stdout);
        _ = c.putchar(0);
    } else {
        for (path) |b| {
            if (b < 32 or b == 127 or b == '\\') {
                _ = c.printf("\\x%02x", @as(c_uint, b));
            } else _ = c.putchar(b);
        }
        _ = c.putchar('\n');
    }
}
fn coverage(verbose: bool, active: bool, label: ?[]u8) !void {
    const s = try db.prepare("SELECT dirty,scanned,overflows,EXISTS(SELECT 1 FROM gaps),EXISTS(SELECT 1 FROM dirs WHERE wd<0) FROM state");
    defer s.free();
    if (!try s.row()) return error.NoState;
    const status: Z = if (s.int(0) != 0) "pendiente" else if (s.int(3) != 0) "parcial" else "sin omisiones registradas";
    const mode: Z = if (!active) "instantánea" else if (s.int(4) != 0) "vigilancia parcial" else "en servicio";
    try access.check();
    if (label) |out| {
        _ = try std.fmt.bufPrintSentinel(out, "{s} · {s}", .{ status, mode }, 0);
        return;
    }
    std.debug.print("{s} | {s} | último escaneo Unix {d} | privado ~/.zifind fuera del índice\n", .{ status, mode, s.int(1) });
    if (!verbose) return;
    std.debug.print("entradas {d} | eventos perdidos (lotes) {d} | directorios sin watch {d}\n", .{ try db.scalar("SELECT count(*) FROM entries"), s.int(2), try db.scalar(if (active) "SELECT count(*) FROM dirs WHERE wd<0" else "SELECT count(*) FROM dirs") });
    const gaps = try db.prepare("SELECT reason,path FROM gaps ORDER BY path");
    defer gaps.free();
    while (try gaps.row()) {
        try access.check();
        _ = c.printf("%s\t", gaps.text(0).ptr);
        printPath(gaps.text(1), false);
    }
}
const Filter = struct {
    kind: Z = "",
    extensions: []const []const u8 = &.{},

    fn matches(self: Filter, name: []const u8, kind: Z) bool {
        if (self.kind.len != 0 and !eq(u8, self.kind, kind)) return false;
        if (self.extensions.len == 0) return true;
        if (self.kind.len == 0 and !eq(u8, kind, "file")) return false;
        // Only the final suffix counts. A leading dot alone denotes a hidden name.
        for (self.extensions) |ext| {
            if (name.len <= ext.len + 1) continue;
            const start = name.len - ext.len;
            if (name[start - 1] == '.' and std.ascii.eqlIgnoreCase(name[start..], ext)) return true;
        }
        return false;
    }
};

fn isExtension(opt: Z) bool {
    return opt.len > 1 and opt[0] == '-' and opt[1] != '-';
}

fn query(home: Z, term: Z, partial: bool, options: []const [*:0]const u8, interactive: bool, exact: bool, active: bool) !void {
    var details = false;
    var nul = false;
    var filter: Filter = .{};
    var extensions: std.ArrayList([]const u8) = .empty;
    defer extensions.deinit(alloc);
    var it: std.process.Args.Iterator = .init(.{ .vector = options });
    while (it.next()) |opt| {
        if (isExtension(opt)) {
            const ext = opt[1..];
            if (ext.len > 253 or ext[0] == '.' or ext[ext.len - 1] == '.' or std.mem.indexOfScalar(u8, ext, '/') != null) return error.InvalidExtension;
            try extensions.append(alloc, ext);
        } else if (eq(u8, opt, "--details")) {
            details = true;
        } else if (eq(u8, opt, "--null")) {
            nul = true;
        } else if (eq(u8, opt, "--type")) {
            filter.kind = it.next() orelse return error.Usage;
            if (!eq(u8, filter.kind, "file") and !eq(u8, filter.kind, "dir") and !eq(u8, filter.kind, "link") and !eq(u8, filter.kind, "other")) return error.Usage;
        } else return error.Usage;
    }
    filter.extensions = extensions.items;
    if (interactive) {
        if (details or nul) return error.Usage;
        var label: [128]u8 = undefined;
        try coverage(false, active, &label);
        return tui.run(home, term, exact, filter, std.mem.sliceTo(&label, 0), fetch);
    }
    if (term.len == 0 or (details and nul)) return error.Usage;
    const substring = partial or (!exact and extensions.items.len != 0);
    try audit.record(term, filter, false, !substring);
    try db.exec("BEGIN");
    try coverage(false, active, null);
    try fetch(home, term, substring, filter, details, nul, null);
    try db.exec("COMMIT");
}

fn fetch(home: Z, term: Z, partial: bool, filter: Filter, details: bool, nul: bool, results: ?*tui.Results) !void {
    const select = "SELECT d.path||'/'||e.name,e.kind,e.dev,e.ino FROM entries e JOIN dirs d ON e.parent=d.id WHERE ";
    // Auto-assigned parent IDs start at 1. Scan the primary tree for
    // substrings instead of doing a random table lookup for every name.
    // by_name is only present once the first full scan has committed.
    // With no search text, discard nonmatching names before joining dirs.
    // Use byte lengths because Linux filenames need not be valid UTF-8.
    const suffix_only = partial and term.len == 0 and filter.extensions.len == 1;
    const s = try db.prepare(if (suffix_only)
        select ++ "e.parent>=1 AND CAST(substr(CAST(e.name AS BLOB),-?1) AS TEXT)=('.'||?2) COLLATE NOCASE"
    else if (partial)
        select ++ "e.parent>=1 AND instr(e.name,?)>0"
    else
        select ++ "e.name=?");
    defer s.free();
    if (suffix_only) {
        const ext = filter.extensions[0];
        try s.bind(.{ ext.len + 1, ext });
    } else try s.bind(.{term});
    var stale: usize = 0;
    var seen: usize = 0;
    while (try s.row()) : (seen += 1) {
        if (seen % 128 == 0) try access.check();
        const path = s.text(0);
        const name = std.fs.path.basename(path);
        if (results != null and partial and eq(u8, name, term)) continue;
        if (!filter.matches(name, s.text(1))) continue;
        // A restored snapshot can refer to a different HOME.
        if (path.len <= home.len or !std.mem.startsWith(u8, path, home) or path[home.len] != '/' or std.mem.indexOf(u8, path, "/../") != null) {
            stale += 1;
            continue;
        }
        const fd = scan.openPath(path, c.O_PATH | c.O_NOFOLLOW);
        if (fd < 0) {
            stale += 1;
            continue;
        }
        defer _ = c.close(fd);
        var st: c.struct_stat = undefined;
        if (c.fstat(fd, &st) != 0 or st.st_dev != @as(u64, @bitCast(s.int(2))) or st.st_ino != @as(u64, @bitCast(s.int(3))) or !eq(u8, scan.kind(st.st_mode), s.text(1))) {
            stale += 1;
            continue;
        }
        if (results) |hits| {
            if (!try hits.add(path, st)) break;
            continue;
        }
        try access.check();
        if (details) _ = c.printf("%s\t%ld\t%lu:%lu\t", s.text(1).ptr, st.st_size, st.st_dev, st.st_ino);
        printPath(path, nul);
    }
    if (results) |hits| {
        hits.stale += stale;
        return;
    }
    if (stale > 0) std.debug.print("{d} rutas desactualizadas o inaccesibles omitidas, reconcilia con --index\n", .{stale});
}

pub fn main(init: std.process.Init) !void {
    var args = init.minimal.args.vector;
    const first: Z = if (args.len > 1) std.mem.span(args[1]) else "";
    const interactive = eq(u8, first, "-i") or eq(u8, first, "--tui") or eq(u8, first, "--interactive");
    if (interactive) args = args[1..];
    const cmd: Z = if (args.len > 1) std.mem.span(args[1]) else if (interactive) "" else "--help";
    if (eq(u8, cmd, "--help")) {
        _ = c.puts(usage);
        return;
    }
    const timed = !interactive and args.len == 3 and !std.mem.startsWith(u8, cmd, "-") and eq(u8, std.mem.span(args[2]), "on");
    const enable = timed or (!interactive and args.len == 2 and (eq(u8, cmd, "on") or eq(u8, cmd, "--unlock")));
    const disable = !interactive and args.len == 2 and (eq(u8, cmd, "off") or eq(u8, cmd, "--lock"));
    const session = !interactive and args.len == 2 and eq(u8, cmd, "--session");
    const history = !interactive and args.len == 2 and eq(u8, cmd, "--history");
    const watch = eq(u8, cmd, "--watch");
    const writer = watch or eq(u8, cmd, "--index");
    const status = eq(u8, cmd, "--status");
    const partial = eq(u8, cmd, "--contains");
    const explicit = partial or eq(u8, cmd, "--exact");
    if (interactive and (writer or status)) return error.Usage;
    if ((explicit and args.len < 3) or (status and args.len != 2) or (!writer and !status and !enable and !disable and !session and !history and !explicit and std.mem.startsWith(u8, cmd, "--"))) return error.Usage;
    var interval: i64 = 3600;
    var excludes: std.ArrayList([*:0]const u8) = .empty;
    defer excludes.deinit(alloc);
    if (writer) {
        var opts: std.process.Args.Iterator = .init(.{ .vector = args[2..] });
        while (opts.next()) |opt| {
            const value = opts.next() orelse return error.Usage;
            if (watch and eq(u8, opt, "--interval")) {
                interval = try std.fmt.parseInt(u32, value, 10);
                if (interval == 0) return error.Usage;
            } else if (eq(u8, opt, "--exclude") and value.len > 0 and std.mem.indexOfScalar(u8, value, '/') == null) {
                try excludes.append(alloc, value.ptr);
            } else return error.Usage;
        }
    }
    const raw = c.getenv("HOME") orelse return error.NoHome;
    if (raw[0] != '/') return error.InvalidHome;
    const root = c.realpath(raw, null) orelse return error.InvalidHome;
    defer c.free(root);
    const home = std.mem.span(root);
    if (home.len <= 1 or c.chdir(root) != 0) return error.InvalidHome;
    _ = c.umask(0o077);
    if (writer and c.mkdir(".zifind", 0o700) != 0 and c.__errno_location().* != c.EEXIST) return error.Storage;
    var st: c.struct_stat = undefined;
    if (c.lstat(".zifind", &st) != 0) {
        std.debug.print("Sin índice. Ejecuta zifind --index o zifind --watch.\n", .{});
        return error.NoIndex;
    }
    if (st.st_uid != c.geteuid() or st.st_mode & (c.S_IFMT | 0o077) != c.S_IFDIR) return error.UnsafeStorage;
    if (enable) return access.unlock(if (timed) cmd else null);
    if (disable) return access.lock();
    if (session) return access.status();
    if (!writer) try access.require();
    if (history) return audit.history();
    const lock = c.open(".zifind/lock", @as(c_int, c.O_NOFOLLOW | c.O_CLOEXEC | (if (writer) @as(c_int, c.O_CREAT | c.O_RDWR) else 0)), @as(c_uint, 0o600));
    if (lock < 0) return error.Lock;
    defer _ = c.close(lock);
    const active = c.flock(lock, (if (writer) @as(c_int, c.LOCK_EX) else @as(c_int, c.LOCK_SH)) | c.LOCK_NB) != 0;
    if (writer and active) return error.AlreadyIndexing;
    if (!writer and !active) _ = c.flock(lock, c.LOCK_UN);
    try db.open(writer);
    defer db.close();
    if (writer) {
        const entry = try db.prepare("INSERT OR REPLACE INTO entries VALUES(?,?,?,?,?,?,?,?)");
        defer entry.free();
        const dir = try db.prepare("INSERT INTO dirs(path,wd) VALUES(?,?) RETURNING id");
        defer dir.free();
        var index = scan.Index{ .home = home, .exclusions = excludes.items, .entry = entry, .directory = dir };
        try index.rebuild(watch, false);
        if (watch) try index.serve(interval);
    } else if (status) {
        try db.exec("BEGIN");
        try coverage(true, active, null);
        try db.exec("COMMIT");
    } else {
        const extension_only = interactive and isExtension(cmd);
        const offset: usize = if (explicit) 3 else if (extension_only) 1 else @min(2, args.len);
        const term: Z = if (explicit) std.mem.span(args[2]) else if (extension_only) "" else cmd;
        try query(home, term, partial, args[offset..], interactive, eq(u8, cmd, "--exact"), active);
    }
}
