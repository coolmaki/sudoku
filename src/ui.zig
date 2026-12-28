const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = std.os.linux;
const meta = std.meta;

const types = @import("types.zig");
const Color = types.Color;

const initial_buffer_capacity: usize = 1024;
const csi = "\x1b[";
const cursor_position_final = "H";
const parameter_separator = ";";

// Escape sequences. "CSI" is the ESC [ prefix terminals use for commands.
const esc = "\x1b";
const enter_alt_screen = esc ++ "[?1049h";
const leave_alt_screen = esc ++ "[?1049l";
pub const hide_cursor = esc ++ "[?25l";
pub const show_cursor = esc ++ "[?25h";
pub const clear_screen = esc ++ "[2J";
pub const cursor_home = esc ++ "[H";
pub const cursor_position = csi ++ "{d};{d}H";

pub const Key = struct {
    value: []const u8,

    pub const a = Key{ .value = "a" };
    pub const b = Key{ .value = "b" };
    pub const c = Key{ .value = "c" };
    pub const d = Key{ .value = "d" };
    pub const e = Key{ .value = "e" };
    pub const f = Key{ .value = "f" };
    pub const g = Key{ .value = "g" };
    pub const h = Key{ .value = "h" };
    pub const i = Key{ .value = "i" };
    pub const j = Key{ .value = "j" };
    pub const k = Key{ .value = "k" };
    pub const l = Key{ .value = "l" };
    pub const m = Key{ .value = "m" };
    pub const n = Key{ .value = "n" };
    pub const o = Key{ .value = "o" };
    pub const p = Key{ .value = "p" };
    pub const q = Key{ .value = "q" };
    pub const r = Key{ .value = "r" };
    pub const s = Key{ .value = "s" };
    pub const t = Key{ .value = "t" };
    pub const u = Key{ .value = "u" };
    pub const v = Key{ .value = "v" };
    pub const w = Key{ .value = "w" };
    pub const x = Key{ .value = "x" };
    pub const y = Key{ .value = "y" };
    pub const z = Key{ .value = "z" };
    pub const n1 = Key{ .value = "1" };
    pub const n2 = Key{ .value = "2" };
    pub const n3 = Key{ .value = "3" };
    pub const n4 = Key{ .value = "4" };
    pub const n5 = Key{ .value = "5" };
    pub const n6 = Key{ .value = "6" };
    pub const n7 = Key{ .value = "7" };
    pub const n8 = Key{ .value = "8" };
    pub const n9 = Key{ .value = "9" };

    pub const ctrl_c = Key{ .value = &.{0x03} };
    pub const up = Key{ .value = esc ++ "[A" };
    pub const down = Key{ .value = esc ++ "[B" };
    pub const right = Key{ .value = esc ++ "[C" };
    pub const left = Key{ .value = esc ++ "[D" };

    pub fn eql(key: Key, other: []const u8) bool {
        return std.mem.eql(u8, key.value, other);
    }
};

pub const KeyOld = enum([]const u8) {};

// Raw-mode read behaviour (termios VMIN / VTIME).
// min_bytes = 0: read() may return with no data.
// timeout = 1: wait up to 1 tenth of a second (VTIME is in deciseconds).
const read_min_bytes: u8 = 0;
const read_timeout_deciseconds: u8 = 1;

const TerminalError = error{
    WriteFailed,
    ReadFailed,
    GetTermiosFailed,
    SetTermiosFailed,
    GetSizeFailed,
};

const Size = struct {
    width: u16,
    height: u16,
};

// ------------------------------------------------------------
//  Colors
// ------------------------------------------------------------

const TerminalColorLayer = struct {
    extended: u8,
    default: u8,
};

const fg_layer = TerminalColorLayer{ .extended = 38, .default = 39 };
const bg_layer = TerminalColorLayer{ .extended = 48, .default = 49 };

const sgr_palette_mode = "5"; // followed by palette index
const sgr_rgb_mode = "2"; // followed by r;g;b

const sgr_default_color_format = csi ++ "{d}m";
const sgr_palette_color_format = csi ++ "{d};" ++ sgr_palette_mode ++ ";{d}m";
const sgr_rgb_color_format = csi ++ "{d};" ++ sgr_rgb_mode ++ ";{d};{d};{d}m";
const sgr_reset_all = csi ++ "0m";

pub const TerminalColor = union(enum) {
    default,
    /// 0-7 standard, 8-15 bright, 16-255 extended palette.
    palette: u8,
    rgb: Color,
};

// ------------------------------------------------------------
//  Terminal
// ------------------------------------------------------------

pub const Terminal = struct {
    original: linux.termios,
    allocator: Allocator,
    buffer: std.ArrayList(u8),

    pub fn init(allocator: Allocator) !Terminal {
        var buffer = try std.ArrayList(u8).initCapacity(allocator, initial_buffer_capacity);
        errdefer buffer.deinit(allocator);

        const original = try getTermios();
        var raw = original;

        raw.iflag.BRKINT = false;
        raw.iflag.ICRNL = false; // don't turn Enter (\r) into \n
        raw.iflag.INPCK = false;
        raw.iflag.ISTRIP = false;
        raw.iflag.IXON = false; // free up Ctrl-S / Ctrl-Q
        raw.oflag.OPOST = false; // no output post-processing
        raw.cflag.CSIZE = .CS8;
        raw.lflag.ECHO = false; // don't print typed keys
        raw.lflag.ICANON = false; // deliver keys immediately, not per line
        raw.lflag.ISIG = false; // Ctrl-C arrives as a byte, not a signal
        raw.lflag.IEXTEN = false;

        raw.cc[@backingInt(linux.V.MIN)] = read_min_bytes;
        raw.cc[@backingInt(linux.V.TIME)] = read_timeout_deciseconds;

        try setTermios(raw);
        try writeRaw(enter_alt_screen ++ hide_cursor ++ clear_screen ++ cursor_home);

        return Terminal{
            .original = original,
            .allocator = allocator,
            .buffer = buffer,
        };
    }

    pub fn deinit(terminal: *Terminal) void {
        writeRaw(sgr_reset_all ++ show_cursor ++ leave_alt_screen) catch {};
        setTermios(terminal.original) catch {};
        terminal.buffer.deinit(terminal.allocator);
    }

    pub fn move(self: *Terminal, row: u16, col: u16) !void {
        try self.buffer.print(self.allocator, cursor_position, .{ row, col });
    }

    pub fn read(_: *Terminal, buffer: []u8) TerminalError!usize {
        while (true) {
            const result = linux.read(linux.STDIN_FILENO, buffer.ptr, buffer.len);
            switch (linux.errno(result)) {
                .SUCCESS => return result,
                .INTR => continue,
                else => return TerminalError.ReadFailed,
            }
        }

        unreachable;
    }

    pub fn write(self: *Terminal, bytes: []const u8) !void {
        try self.buffer.appendSlice(self.allocator, bytes);
    }

    pub fn writeAll(self: *Terminal, bytes: []const u8) !void {
        try self.write(bytes);
        try self.flush();
    }

    pub fn fmtWrite(self: *Terminal, comptime fmt: []const u8, args: anytype) !void {
        try self.buffer.print(self.allocator, fmt, args);
    }

    pub fn fmtWriteAll(self: *Terminal, comptime fmt: []const u8, args: anytype) !void {
        try self.fmtWrite(fmt, args);
        try self.flush();
    }

    pub fn setfg(terminal: *Terminal, color: TerminalColor) !void {
        try terminal.setColor(fg_layer, color);
    }

    pub fn setbg(terminal: *Terminal, color: TerminalColor) !void {
        try terminal.setColor(bg_layer, color);
    }

    pub fn resetStyle(terminal: *Terminal) !void {
        try terminal.write(sgr_reset_all);
    }

    fn setColor(terminal: *Terminal, layer: TerminalColorLayer, color: TerminalColor) !void {
        switch (color) {
            .default => try terminal.fmtWrite(sgr_default_color_format, .{layer.default}),
            .palette => |i| try terminal.fmtWrite(sgr_palette_color_format, .{ layer.extended, i }),
            .rgb => |c| try terminal.fmtWrite(sgr_rgb_color_format, .{ layer.extended, c.r, c.g, c.b }),
        }
    }

    pub fn showCursor(self: *Terminal) !void {
        try self.buffer.appendSlice(self.allocator, show_cursor);
    }

    pub fn hideCursor(self: *Terminal) !void {
        try self.buffer.appendSlice(self.allocator, hide_cursor);
    }

    pub fn clear(self: *Terminal) !void {
        try self.buffer.appendSlice(self.allocator, sgr_reset_all ++ clear_screen);
    }

    pub fn flush(self: *Terminal) !void {
        try writeRaw(self.buffer.items);
        self.buffer.shrinkRetainingCapacity(0);
    }

    pub fn getSize(_: *Terminal) TerminalError!Size {
        var window_size: WindowSize = undefined;
        const result = linux.ioctl(linux.STDOUT_FILENO, linux.T.IOCGWINSZ, @intFromPtr(&window_size));
        if (linux.errno(result) != .SUCCESS) return TerminalError.GetSizeFailed;
        return Size{ .width = window_size.ws_col, .height = window_size.ws_row };
    }
};

fn writeRaw(bytes: []const u8) TerminalError!void {
    var written: usize = 0;
    while (written < bytes.len) {
        const result = linux.write(linux.STDOUT_FILENO, bytes.ptr + written, bytes.len - written);

        switch (linux.errno(result)) {
            .SUCCESS => written += result,
            .INTR => continue, // interrupted by a signal, retry
            else => return TerminalError.WriteFailed,
        }
    }
}

fn getTermios() TerminalError!linux.termios {
    var settings: linux.termios = undefined;
    const result = linux.ioctl(linux.STDIN_FILENO, linux.T.CGETS, @intFromPtr(&settings));
    if (linux.errno(result) != .SUCCESS) return TerminalError.GetTermiosFailed;
    return settings;
}

fn setTermios(settings: linux.termios) TerminalError!void {
    const result = linux.ioctl(linux.STDIN_FILENO, linux.T.CSETSF, @intFromPtr(&settings));
    if (linux.errno(result) != .SUCCESS) return TerminalError.SetTermiosFailed;
}

// https://www.man7.org/linux/man-pages/man2/TIOCSWINSZ.2const.html
const WindowSize = extern struct {
    ws_row: u16,
    ws_col: u16,
    ws_xpixel: u16, // unused
    ws_ypixel: u16, // unused
};
