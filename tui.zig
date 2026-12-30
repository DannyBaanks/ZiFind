// ncursesw owns terminal modes, key decoding, resize and Unicode cell widths.
// All searches, selection state and validation stay in Zig.
const std = @import("std");
const access = @import("access.zig");
const db = @import("database.zig");
const c = db.c;
const Z = db.Z;
const ui = @cImport({
    @cUndef("_FORTIFY_SOURCE");
    @cDefine("NCURSES_NOMACROS", "1");
    @cInclude("locale.h");
    @cInclude("ncursesw/curses.h");
});
const alloc = std.heap.c_allocator;
const Window = *ui.WINDOW;
const limit = 500;
const Hit = struct { path: Z, dev: u64, ino: u64, mode: c.mode_t };

pub const Results = struct {
    list: std.ArrayList(Hit) = .empty,
    more: bool = false,
    stale: usize = 0,

    fn clear(self: *Results) void {
        for (self.list.items) |hit| alloc.free(hit.path);
        self.list.clearRetainingCapacity();
        self.more = false;
        self.stale = 0;
    }

    pub fn add(self: *Results, path: Z, st: c.struct_stat) !bool {
        if (self.list.items.len == limit) {
            self.more = true;
            return false;
        }
        const owned = try alloc.dupeZ(u8, path);
        errdefer alloc.free(owned);
        try self.list.append(alloc, .{ .path = owned, .dev = st.st_dev, .ino = st.st_ino, .mode = st.st_mode & c.S_IFMT });
        return true;
    }
};

// Render into a one-row window. ncurses clips long paths and cannot
// interpret terminal escapes, tabs or newlines from a filename.
fn line(win: Window, y: c_int, pair: c_short, bold: bool, text: []const u8) void {
    const width = ui.getmaxx(win);
    const row = ui.derwin(win, 1, width, y, 0) orelse return;
    defer _ = ui.delwin(row);
    _ = ui.wattr_set(row, if (bold) ui.A_BOLD else 0, pair, null);
    if (pair == 2) {
        _ = ui.whline(row, ' ', width);
        _ = ui.wmove(row, 0, 0);
    }
    var start: usize = 0;
    for (text, 0..) |b, i| {
        if (b >= 32 and b != 127) continue;
        if (i > start and ui.waddnstr(row, text[start..].ptr, @intCast(i - start)) == ui.ERR) break;
        var buf: [4]u8 = undefined;
        const escaped = std.fmt.bufPrint(&buf, "\\x{x:0>2}", .{b}) catch unreachable;
        if (ui.waddnstr(row, escaped.ptr, 4) == ui.ERR) break;
        start = i + 1;
    } else {
        if (text.len > start) _ = ui.waddnstr(row, text[start..].ptr, @intCast(text.len - start));
    }
    _ = ui.wsyncup(row);
}

fn draw(win: Window, home: Z, term: []const u8, results: *const Results, selected: usize, pending: bool, status: []const u8, formats: []const u8) usize {
    const rows = ui.getmaxy(win);
    _ = ui.werase(win);
    defer _ = ui.wrefresh(win);
    if (rows < 8 or ui.getmaxx(win) < 30) {
        line(win, 0, 1, true, "Amplía la terminal · Esc");
        return 0;
    }
    const page: usize = @intCast(@divTrunc(rows - 5, 2));
    var buf: [8192]u8 = undefined;
    const items = results.list.items;
    line(win, 0, 1, true, std.fmt.bufPrint(&buf, " ZiFind   {s}", .{status}) catch unreachable);
    line(win, 1, 0, true, std.fmt.bufPrint(&buf, " Buscar   {s}▏", .{term}) catch unreachable);
    if (formats.len > 0) line(win, 2, 1, false, formats);
    if (term.len == 0 and formats.len == 0) {
        line(win, 3, 0, false, " Escribe un nombre o fragmento");
    } else if (pending) {
        line(win, 3, 0, false, " Buscando…");
    } else if (items.len == 0) {
        line(win, 3, 0, false, " Sin coincidencias en el índice");
    } else {
        const first = selected / page * page;
        for (items[first..@min(first + page, items.len)], 0..) |hit, i| {
            const active = first + i == selected;
            const y: c_int = @intCast(3 + i * 2);
            const split = std.mem.lastIndexOfScalar(u8, hit.path, '/').?;
            const suffix: []const u8 = if (hit.mode == c.S_IFDIR) "/" else if (hit.mode == c.S_IFLNK) " @" else "";
            line(win, y, if (active) 2 else 0, active, std.fmt.bufPrint(&buf, " {s} {s}{s}", .{ if (active) @as([]const u8, "›") else " ", hit.path[split + 1 ..], suffix }) catch unreachable);
            const parent = hit.path[home.len..split];
            // Keep the deepest parent visible on narrow screens.
            const width: usize = @intCast(ui.getmaxx(win) - 9);
            var offset = parent.len -| width;
            while (offset < parent.len and parent[offset] & 0xc0 == 0x80) offset += 1;
            line(win, y + 1, if (active) 2 else 0, false, std.fmt.bufPrint(&buf, "   ~{s}{s}", .{ if (offset > 0) @as([]const u8, "…") else "", parent[offset..] }) catch unreachable);
        }
    }
    if (!pending and (term.len > 0 or formats.len > 0)) {
        line(win, rows - 2, 1, false, std.fmt.bufPrint(&buf, " {d}/{d}{s}  {s}", .{ if (items.len == 0) 0 else selected + 1, items.len, if (results.more) @as([]const u8, "+ · afina la búsqueda") else "", if (results.stale != 0) @as([]const u8, "Rutas obsoletas omitidas") else "" }) catch unreachable);
    }
    line(win, rows - 1, 0, true, " ↑↓ Mover   Enter Mostrar en Archivos   Esc Salir   Ctrl+U Limpiar");
    return page;
}

fn choose(home: Z, initial: Z, exact: bool, filter: anytype, results: *Results, status: []const u8, comptime fetch: anytype) !?Hit {
    if (c.isatty(0) == 0 or c.isatty(1) == 0) return error.TerminalRequired;
    _ = ui.setlocale(ui.LC_CTYPE, "");
    const win = ui.initscr() orelse return error.Terminal;
    defer _ = ui.endwin();
    _ = ui.raw();
    _ = ui.noecho();
    _ = ui.keypad(win, true);
    _ = ui.curs_set(0);
    _ = ui.set_escdelay(50);
    _ = ui.define_key("\x1b[A", ui.KEY_UP);
    _ = ui.define_key("\x1b[B", ui.KEY_DOWN);
    if (ui.has_colors()) {
        _ = ui.start_color();
        _ = ui.use_default_colors();
        _ = ui.init_pair(1, ui.COLOR_CYAN, -1);
        _ = ui.init_pair(2, ui.COLOR_BLACK, ui.COLOR_CYAN);
    }
    var buf: [256]u8 = undefined;
    if (initial.len >= buf.len) return error.NameTooLong;
    @memcpy(buf[0..initial.len], initial);
    var len = initial.len;
    var selected: usize = 0;
    var formats: std.ArrayList(u8) = .empty;
    defer formats.deinit(alloc);
    if (filter.extensions.len > 0) {
        try formats.appendSlice(alloc, " Formato ");
        for (filter.extensions) |ext| {
            try formats.appendSlice(alloc, " .");
            try formats.appendSlice(alloc, ext);
        }
    }
    var pending = len > 0 or formats.items.len > 0;
    while (true) {
        try access.check();
        const page = draw(win, home, buf[0..len], results, selected, pending, status, formats.items);
        ui.wtimeout(win, if (pending) 120 else 250);
        const key = ui.wgetch(win);
        try access.check();
        if (key == 27 or key == 3 or key == 4) return null;
        if (pending and (key == ui.ERR or key == 10 or key == 13 or key == ui.KEY_ENTER or key == ui.KEY_UP or key == ui.KEY_DOWN)) {
            buf[len] = 0;
            const term = buf[0..len :0];
            try @import("audit.zig").record(term, filter, true, exact);
            // Never pin a WAL reader while waiting for keyboard input.
            try db.exec("BEGIN");
            errdefer db.exec("ROLLBACK") catch {};
            try fetch(home, term, false, filter, false, false, results);
            if (!exact and !results.more) try fetch(home, term, true, filter, false, false, results);
            try db.exec("COMMIT");
            pending = false;
            if (key != ui.KEY_UP and key != ui.KEY_DOWN) continue;
        }
        const count = results.list.items.len;
        switch (key) {
            ui.KEY_UP => selected -|= 1,
            ui.KEY_DOWN => selected = @min(count -| 1, selected + 1),
            ui.KEY_PPAGE => selected -|= page,
            ui.KEY_NPAGE => selected = @min(count -| 1, selected + page),
            ui.KEY_HOME => selected = 0,
            ui.KEY_END => selected = count -| 1,
            10, 13, ui.KEY_ENTER => if (page > 0 and count > 0) return results.list.items[selected],
            ui.ERR => if (c.feof(c.stdin) != 0) return null else continue,
            else => {
                switch (key) {
                    21 => len = 0,
                    8, 127, ui.KEY_BACKSPACE => {
                        if (len == 0) continue;
                        len -= 1;
                        while (len > 0 and buf[len] & 0xc0 == 0x80) len -= 1;
                    },
                    32...126, 128...255 => {
                        if (len == buf.len - 1) continue;
                        buf[len] = @intCast(key);
                        len += 1;
                    },
                    else => continue,
                }
                selected = 0;
                results.clear();
                pending = len > 0 or formats.items.len > 0;
            },
        }
    }
}

pub fn run(home: Z, initial: Z, exact: bool, filter: anytype, status: []const u8, comptime fetch: anytype) !void {
    var results: Results = .{};
    defer results.list.deinit(alloc);
    defer results.clear();
    const hit = try choose(home, initial, exact, filter, &results, status, fetch) orelse return;
    const fd = @import("scan.zig").openPath(hit.path, c.O_PATH | c.O_NOFOLLOW);
    if (fd < 0) return error.SelectionChanged;
    defer _ = c.close(fd);
    var st: c.struct_stat = undefined;
    if (c.fstat(fd, &st) != 0 or hit.dev != st.st_dev or hit.ino != st.st_ino or hit.mode != st.st_mode & c.S_IFMT) return error.SelectionChanged;
    // Pass one absolute argv element, never shell code or an open request.
    const args = [_:null]?[*:0]const u8{ "nautilus", "--select", hit.path.ptr };
    try access.check();
    _ = c.execvp("nautilus", @ptrCast(&args));
    return error.NautilusUnavailable;
}
