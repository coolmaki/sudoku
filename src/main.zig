const std = @import("std");
const Io = std.Io;

const core = @import("core.zig");
const Board = core.Board;
const Cell = core.Cell;
const Difficulty = core.Difficulty;

const theme = @import("theme.zig");
const ColorPalette = theme.ColorPalette;
const Theme = theme.Theme;
const getThemePalette = theme.getThemePalette;

const ui = @import("ui.zig");
const TerminalColor = ui.TerminalColor;
const Key = ui.Key;
const Terminal = ui.Terminal;

var row_offset: u16 = 0;
var col_offset: u16 = 0;

pub fn main(init: std.process.Init) !void {
    const io = init.io;

    var terminal = try Terminal.init(init.gpa);
    defer terminal.deinit();

    var board = Board.init();
    var is_loading = true;
    var loading_task = io.async(drawLoading, .{ io, &terminal, &is_loading });
    defer loading_task.cancel(io) catch {};

    core.generateGame(&board, 69, Difficulty.medium);

    is_loading = false;
    try loading_task.await(io);

    try terminal.clear();
    try terminal.writeAll("DONE!");

    var input: [32]u8 = undefined;
    var crow: u16 = 0;
    var ccol: u16 = 0;
    var has_update = true;

    while (true) {
        const size = try terminal.getSize();
        row_offset = size.height / 2 - cell_rows * (9 / 2);
        col_offset = size.width / 2 - cell_cols * (9 / 2);

        if (has_update) {
            try drawBoard(&terminal, &board, crow, ccol);
            has_update = false;
        }

        const input_len = try terminal.read(&input);
        if (input_len == 0) continue; // timeout, no key pressed

        const b = input[0..input_len];

        const exit = Key.ctrl_c.eql(b) or Key.q.eql(b);
        if (exit) break;
        if (isKey(b, .{ Key.h, Key.left }) and ccol > 0) {
            ccol -= 1;
            has_update = true;
        } else if (isKey(b, .{ Key.j, Key.down }) and crow < 8) {
            crow += 1;
            has_update = true;
        } else if (isKey(b, .{ Key.k, Key.up }) and crow > 0) {
            crow -= 1;
            has_update = true;
        } else if (isKey(b, .{ Key.l, Key.right }) and ccol < 8) {
            ccol += 1;
            has_update = true;
        } else if (isKey(b, .{ Key.n1, Key.n2, Key.n3, Key.n4, Key.n5, Key.n6, Key.n7, Key.n8, Key.n9 })) {
            const n = try std.fmt.parseInt(u4, b, 10);
            var cell = board.cell(crow, ccol);
            if (!cell.is_fixed) {
                cell.value = n;
                has_update = true;
            }
        }
    }
}

fn isKey(b: []const u8, others: anytype) bool {
    inline for (others) |other| {
        if (other.eql(b)) return true;
    }
    return false;
}

fn drawLoading(io: Io, terminal: *Terminal, is_loading: *bool) !void {
    const text = "LOADING...";
    const text_len = 7;
    const steps = 4;
    var step: u16 = 0;

    while (is_loading.*) {
        try terminal.clear();
        try terminal.move(2, 2);

        const step_text_len = text_len + step;
        const step_text = text[0..step_text_len];

        try terminal.writeAll(step_text);
        try io.sleep(.fromMilliseconds(200), .awake);

        step = (step + 1) % steps;
    }
}

const CellColors = struct { bg: TerminalColor, fg: TerminalColor };
const BoxColors = struct { dark: TerminalColor, light: TerminalColor };

const GamePalette = struct {
    even_box: BoxColors,
    odd_box: BoxColors,
    fixed: TerminalColor,
    value: TerminalColor,
    note: TerminalColor,
    conflict: TerminalColor,
    cursor: CellColors,
    match: CellColors, // same digit as cursor
};

fn convertPalette(p: *const ColorPalette) GamePalette {
    const bg = p.background;
    return GamePalette{ .even_box = .{
        .dark = TerminalColor{ .rgb = theme.mix(bg, p.foreground, 8) },
        .light = TerminalColor{ .rgb = theme.mix(bg, p.foreground, 15) },
    }, .odd_box = .{
        .dark = TerminalColor{ .rgb = theme.mix(bg, p.ansi_4, 18) },
        .light = TerminalColor{ .rgb = theme.mix(bg, p.foreground, 27) },
    }, .fixed = TerminalColor{ .rgb = p.bold }, .value = TerminalColor{ .rgb = p.ansi_12 }, .note = TerminalColor{ .rgb = p.foreground }, .conflict = TerminalColor{ .rgb = p.ansi_9 }, .cursor = .{
        .bg = TerminalColor{ .rgb = p.ansi_3 },
        .fg = TerminalColor{ .rgb = bg },
    }, .match = .{
        .bg = TerminalColor{ .rgb = p.selection_background },
        .fg = TerminalColor{ .rgb = p.selected_text },
    } };
}

const palette = convertPalette(getThemePalette(.github_dark));

fn drawCell(terminal: *Terminal, row: u16, col: u16, value: u4, crow: u16, ccol: u16) !void {
    const isCursor = row == crow and col == ccol;
    const isEvenBox = row / 3 % 2 == col / 3 % 2;
    const isEvenCell = row % 2 == col % 2;
    const c = if (isEvenBox) palette.even_box else palette.odd_box;

    const fg = if (isCursor) palette.cursor.fg else palette.value;
    const bg = if (isCursor) palette.cursor.bg else if (isEvenCell) c.light else c.dark;

    try terminal.setfg(fg);
    try terminal.setbg(bg);

    const d = switch (value) {
        1 => Digit.d1,
        2 => Digit.d2,
        3 => Digit.d3,
        4 => Digit.d4,
        5 => Digit.d5,
        6 => Digit.d6,
        7 => Digit.d7,
        8 => Digit.d8,
        9 => Digit.d9,
        else => Digit.none,
    };

    try drawDigit(terminal, d, row, col);
}

fn drawBoard(terminal: *Terminal, board: *Board, crow: u16, ccol: u16) !void {
    try terminal.clear();

    for (0..9) |i| {
        for (0..9) |j| {
            const row: u16 = @intCast(i);
            const col: u16 = @intCast(j);
            const cell = board.cell(row, col);
            try drawCell(terminal, row, col, cell.value, crow, ccol);
        }
    }

    try terminal.flush();
}

const cell_rows = 3;
const cell_cols = 7;

fn drawDigit(terminal: *Terminal, digit: Digit, row: u16, col: u16) !void {
    for (0..Digit.rows) |i| {
        const trow = row * cell_rows + @as(u16, @intCast(i)) + row_offset;
        const tcol = col * cell_cols + col_offset;
        try terminal.move(trow, tcol);
        const line = digit.getRow(i * 2);
        for (line) |code| {
            const glyph = switch (code) {
                '#' => "█",
                '^' => "▀",
                '_' => "▄",
                else => " ",
            };

            try terminal.write(glyph);
        }
    }
}

const Digit = struct {
    pub const rows = 4;
    const cols = 9;
    const E = 0b000000000;
    const F = 0b011111110;
    const L = 0b011000000;
    const R = 0b000000110;
    const B = L | R;

    value: [8]u9,

    pub const none = Digit{ .value = .{ E, E, E, E, E, E, E, E } };
    pub const d1 = Digit{ .value = .{ E, E, 0b000111000, 0b000011000, 0b000011000, 0b000011000, 0b000011000, 0b000111100 } };
    pub const d2 = Digit{ .value = .{ E, E, F, R, F, L, L, F } };
    pub const d3 = Digit{ .value = .{ E, E, F, R, F, R, R, F } };
    pub const d4 = Digit{ .value = .{ E, E, B, B, F, R, R, R } };
    pub const d5 = Digit{ .value = .{ E, E, F, L, F, R, R, F } };
    pub const d6 = Digit{ .value = .{ E, E, F, L, F, B, B, F } };
    pub const d7 = Digit{ .value = .{ E, E, F, R, R, R, R, R } };
    pub const d8 = Digit{ .value = .{ E, E, F, B, F, B, B, F } };
    pub const d9 = Digit{ .value = .{ E, E, F, B, F, R, R, F } };

    pub fn getRow(d: Digit, row: usize) [9]u8 {
        var drow: [9]u8 = undefined;
        for (0..cols) |i| {
            const top = (d.value[row] >> @as(u4, @intCast(i))) & 1 == 1;
            const bot = (d.value[row + 1] >> @as(u4, @intCast(i))) & 1 == 1;
            const c: u8 = if (top and bot) '#' else if (top) '^' else if (bot) '_' else ' ';
            drow[cols - 1 - i] = c;
        }

        return drow;
    }
};
