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

const assets = @import("assets.zig");

const ui = @import("ui.zig");
const TerminalColor = ui.TerminalColor;
const Key = ui.Key;
const Terminal = ui.Terminal;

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
    var has_update = true;

    var state = UiState{
        .origin = .{ .row = 0, .col = 0 },
        .cursor = .{ .row = 0, .col = 0 },
        .selected = board.cells[0],
    };

    var notes_enabled = false;

    while (true) {
        const size = try terminal.getSize();
        state.origin.row = size.height / 2 - assets.grid_rows / 2;
        state.origin.col = size.width / 2 - assets.grid_cols / 2;

        if (has_update) {
            state.selected = board.cell(state.cursor.row, state.cursor.col).*;
            try terminal.clear();
            try terminal.setbg(palette.background);
            try terminal.setfg(palette.border);
            for (0..assets.grid.len) |i| {
                try terminal.move(state.origin.row + @as(u16, @intCast(i)), state.origin.col);
                const string = assets.grid[i];
                try terminal.write(string);
            }

            for (0..9) |i| {
                for (0..9) |j| {
                    const row: u16 = @intCast(i);
                    const col: u16 = @intCast(j);
                    const cell = board.cell(row, col);
                    try drawCell(&terminal, state, cell.*, .{ .row = row, .col = col });
                }
            }

            try terminal.setbg(palette.background);
            try terminal.setfg(palette.cursor);
            const cp = gptotp(state, state.cursor);
            try terminal.move(cp.row, cp.col);
            try terminal.write("╭");
            try terminal.move(cp.row, cp.col + 6);
            try terminal.write("╮");
            try terminal.move(cp.row + 2, cp.col);
            try terminal.write("╰");
            try terminal.move(cp.row + 2, cp.col + 6);
            try terminal.write("╯");

            try terminal.flush();
            has_update = false;
        }

        const input_len = try terminal.read(&input);
        if (input_len == 0) continue; // timeout, no key pressed

        const b = input[0..input_len];

        const exit = Key.ctrl_c.eql(b) or Key.q.eql(b);
        if (exit) break;
        if (isKey(b, .{ Key.h, Key.left }) and state.cursor.col > 0) {
            state.cursor.col -= 1;
            has_update = true;
        } else if (isKey(b, .{ Key.j, Key.down }) and state.cursor.row < 8) {
            state.cursor.row += 1;
            has_update = true;
        } else if (isKey(b, .{ Key.k, Key.up }) and state.cursor.row > 0) {
            state.cursor.row -= 1;
            has_update = true;
        } else if (isKey(b, .{ Key.l, Key.right }) and state.cursor.col < 8) {
            state.cursor.col += 1;
            has_update = true;
        } else if (isKey(b, .{Key.n})) {
            notes_enabled = !notes_enabled;
        } else if (isKey(b, .{Key.d})) {
            var cell = board.cell(state.cursor.row, state.cursor.col);
            if (!cell.is_fixed) {
                cell.value = 0;
                cell.notes = 0;
            }
            has_update = true;
        } else if (isKey(b, .{ Key.n1, Key.n2, Key.n3, Key.n4, Key.n5, Key.n6, Key.n7, Key.n8, Key.n9 })) {
            const n = try std.fmt.parseInt(u4, b, 10);
            var cell = board.cell(state.cursor.row, state.cursor.col);
            if (!cell.is_fixed) {
                const note: u9 = @as(u9, 1) << (n - 1);
                if (notes_enabled) {
                    cell.value = 0;
                    cell.notes ^= note;
                } else {
                    cell.value = n;
                    cell.notes = 0;
                    for (0..9) |i_raw| {
                        const i: u16 = @intCast(i_raw);
                        const row_match = board.cell(state.cursor.row, i);
                        if (i != state.cursor.col and row_match.notes > 0) row_match.notes &= ~note;
                        const col_match = board.cell(i, state.cursor.col);
                        if (i != state.cursor.row and col_match.notes > 0) col_match.notes &= ~note;
                    }
                }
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

const GamePalette = struct {
    background: TerminalColor,
    border: TerminalColor,
    fixed: TerminalColor,
    value: TerminalColor,
    note: TerminalColor,
    conflict: TerminalColor,
    cursor: TerminalColor,
    match: TerminalColor, // same digit as cursor
};

fn convertPalette(p: *const ColorPalette) GamePalette {
    return GamePalette{
        .background = .{ .rgb = p.background },
        .border = .{ .rgb = theme.mix(p.background, p.foreground, 45) },
        .fixed = .{ .rgb = p.bold },
        .value = .{ .rgb = p.ansi_12 },
        .note = .{ .rgb = p.foreground },
        .conflict = .{ .rgb = p.ansi_9 },
        .cursor = .{ .rgb = p.ansi_3 },
        .match = .{ .rgb = p.ansi_2 },
    };
}

const palette = convertPalette(getThemePalette(.github_dark));

const Position = struct {
    row: u16,
    col: u16,
};

const UiState = struct {
    origin: Position,
    cursor: Position,
    selected: Cell,
};

fn gptotp(state: UiState, p: Position) Position {
    return Position{
        .row = state.origin.row + assets.cell_border + p.row * (assets.cell_rows + assets.cell_border),
        .col = 1 + state.origin.col + assets.cell_border + p.col * (assets.cell_cols + assets.cell_border),
    };
}

fn getCellColors(state: UiState, cell: Cell, gp: Position) CellColors {
    const is_selected = state.cursor.row == gp.row and state.cursor.col == gp.col;
    var c = CellColors{
        .bg = palette.background,
        .fg = palette.value,
    };

    if (is_selected) {
        c.fg = palette.cursor;
    } else if (state.selected.value == cell.value) {
        c.fg = palette.match;
    } else if (cell.is_fixed) {
        c.fg = palette.fixed;
    } else if (cell.value > 0) {
        c.fg = palette.value;
    } else {
        c.fg = palette.note;
    }

    return c;
}

fn drawCell(terminal: *Terminal, state: UiState, cell: Cell, gp: Position) !void {
    const colors = getCellColors(state, cell, gp);
    try terminal.setbg(colors.bg);
    try terminal.setfg(colors.fg);

    if (cell.value == 0) {
        try drawNotes(terminal, state, cell.notes, gp);
        return;
    }

    const digit = switch (cell.value) {
        1 => &assets.one,
        2 => &assets.two,
        3 => &assets.three,
        4 => &assets.four,
        5 => &assets.five,
        6 => &assets.six,
        7 => &assets.seven,
        8 => &assets.eight,
        9 => &assets.nine,
        else => &assets.empty,
    };

    try drawDigit(terminal, state, digit, gp);
}

fn drawDigit(terminal: *Terminal, state: UiState, digit: *const assets.Digit, gp: Position) !void {
    const tp = gptotp(state, gp);
    for (0..digit.len) |i| {
        const string = digit[i];
        try terminal.move(tp.row + @as(u16, @intCast(i)), tp.col);
        try terminal.write(string);
    }
}

fn drawNotes(terminal: *Terminal, state: UiState, notes: u9, gp: Position) !void {
    const tp = gptotp(state, gp);
    const is_selected = state.cursor.row == gp.row and state.cursor.col == gp.col;

    for (0..9) |i| {
        if ((notes >> @as(u4, @intCast(i))) & 1 != 1) continue;
        const row_offset = @as(u16, @intCast(i)) / 3;
        const col_offset = 1 + @as(u16, @intCast(i)) % 3 * 2;
        const value: u4 = @intCast(i + 1);
        const fg = if (is_selected) palette.cursor else if (value == state.selected.value) palette.match else palette.note;
        try terminal.setfg(fg);
        try terminal.move(tp.row + row_offset, tp.col + col_offset);
        try terminal.fmtWrite("{d}", .{value});
    }
}
