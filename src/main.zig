const std = @import("std");
const Io = std.Io;

const core = @import("core.zig");
const GameState = core.State;
const Cell = core.Cell;
const GridPosition = core.CellGridPosition;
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

fn generateSeed(io: std.Io) u64 {
    var source: std.Random.IoSource = .{ .io = io };
    const random = source.interface();
    return random.int(u64);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var args = init.minimal.args.iterate();
    _ = args.skip(); // skip the program name

    var terminal = try Terminal.init(init.gpa);
    defer terminal.deinit();

    var state = GameState.init(init.gpa);
    defer state.deinit();

    var is_loading = true;
    var loading_task = io.async(drawLoading, .{ io, &terminal, &is_loading });
    defer loading_task.cancel(io) catch {};

    const seed = if (args.next()) |arg| try std.fmt.parseInt(u64, arg, 10) else generateSeed(init.io);
    core.generateGame(&state, seed, Difficulty.medium);

    is_loading = false;
    try loading_task.await(io);

    try terminal.clear();

    var input: [32]u8 = undefined;
    var has_update = true;

    var ui_state = UiState{
        .origin = .{ .row = 0, .col = 0 },
        .cursor = .{ .row = 0, .col = 0 },
        .selected = state.data[0],
    };

    var notes_enabled = false;

    while (true) {
        const size = try terminal.getSize();
        ui_state.origin.row = size.height / 2 - assets.grid_rows / 2;
        ui_state.origin.col = size.width / 2 - assets.grid_cols / 2;

        if (has_update) {
            const cursor = GridPosition{ .row = ui_state.cursor.row, .col = ui_state.cursor.col };
            ui_state.selected = state.getCell(cursor);
            try terminal.clear();
            try terminal.setbg(palette.background);
            try terminal.setfg(palette.border);
            try terminal.move(ui_state.origin.row - 1, ui_state.origin.col + 1);
            try terminal.fmtWrite("seed: {d}", .{seed});
            for (0..assets.grid.len) |i| {
                try terminal.move(ui_state.origin.row + @as(u16, @intCast(i)), ui_state.origin.col);
                const string = assets.grid[i];
                try terminal.write(string);
            }

            for (0..9) |i| {
                for (0..9) |j| {
                    const row: u16 = @intCast(i);
                    const col: u16 = @intCast(j);
                    const gp = GridPosition{ .row = row, .col = col };
                    const cell = state.getCell(gp);
                    try drawCell(&terminal, ui_state, &state, cell, gp);
                }
            }

            try drawCursor(&terminal, ui_state);

            try terminal.flush();
            has_update = false;
        }

        const input_len = try terminal.read(&input);
        if (input_len == 0) continue; // timeout, no key pressed

        const b = input[0..input_len];

        const exit = Key.ctrl_c.eql(b) or Key.q.eql(b);
        if (exit) break;
        if (isKey(b, .{ Key.h, Key.left }) and ui_state.cursor.col > 0) {
            ui_state.cursor.col -= 1;
            has_update = true;
        } else if (isKey(b, .{ Key.j, Key.down }) and ui_state.cursor.row < 8) {
            ui_state.cursor.row += 1;
            has_update = true;
        } else if (isKey(b, .{ Key.k, Key.up }) and ui_state.cursor.row > 0) {
            ui_state.cursor.row -= 1;
            has_update = true;
        } else if (isKey(b, .{ Key.l, Key.right }) and ui_state.cursor.col < 8) {
            ui_state.cursor.col += 1;
            has_update = true;
        } else if (isKey(b, .{Key.n})) {
            notes_enabled = !notes_enabled;
        } else if (isKey(b, .{Key.d})) {
            const clear_value = core.ClearValueEvent{ .position = .{ .grid = ui_state.cursor } };
            state.apply(.{ .clear_value = clear_value });
            has_update = true;
        } else if (isKey(b, .{ Key.n1, Key.n2, Key.n3, Key.n4, Key.n5, Key.n6, Key.n7, Key.n8, Key.n9 })) {
            const value = try std.fmt.parseInt(u4, b, 10);
            const cell = state.getCell(ui_state.cursor);
            const e = if (notes_enabled) set_value: {
                break :set_value core.Event{ .set_value = .{ .value = value, .position = .{ .grid = ui_state.cursor } } };
            } else toggle_note: {
                break :toggle_note core.Event{ .toggle_note = .{ .value = value, .position = .{ .grid = ui_state.cursor } } };
            };

            switch (cell) {
                .fixed => {},
                else => state.apply(e),
            }

            has_update = true;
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
        .fixed = .{ .rgb = theme.mix(p.background, p.foreground, 45) },
        .value = .{ .rgb = p.bold },
        .note = .{ .rgb = p.foreground },
        .conflict = .{ .rgb = p.ansi_9 },
        .cursor = .{ .rgb = p.ansi_3 },
        .match = .{ .rgb = p.ansi_12 },
    };
}

const palette = convertPalette(getThemePalette(.github_dark));

const TerminalPosition = struct { row: u16, col: u16 };

const UiState = struct {
    origin: TerminalPosition,
    cursor: GridPosition,
    selected: Cell,
};

const CellState = packed struct(u8) {
    cursor: bool = false,
    match: bool = false,
    conflict: bool = false,
    is_fixed: bool = false,
    is_notes: bool = false,
    _: u3,

    pub fn toColor(state: CellState) TerminalColor {
        if (state.cursor) return palette.cursor;
        if (state.conflict and !state.is_fixed) return palette.conflict;
        if (state.match) return palette.match;
        if (state.is_fixed) return palette.fixed;
        if (state.is_notes) return palette.note;
        return palette.value;
    }
};

fn cellsMatch(a: Cell, b: Cell) bool {
    const maskA: u9 = switch (a) {
        .empty => 0,
        .fixed => |value| 1 << value,
        .value => |value| 1 << value,
        .notes => |notes| notes,
    };

    const maskB: u9 = switch (b) {
        .empty => 0,
        .fixed => |value| 1 << value,
        .value => |value| 1 << value,
        .notes => |notes| notes,
    };

    return (maskA & maskB) > 0;
}

fn gptotp(state: UiState, gp: GridPosition) TerminalPosition {
    return TerminalPosition{
        .row = state.origin.row + assets.cell_border + gp.row * (assets.cell_rows + assets.cell_border),
        .col = 1 + state.origin.col + assets.cell_border + gp.col * (assets.cell_cols + assets.cell_border),
    };
}

fn drawCursor(terminal: *Terminal, state: UiState) !void {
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
}

fn drawCell(terminal: *Terminal, ui_state: UiState, state: *GameState, cell: Cell, gp: GridPosition) !void {
    switch (cell) {
        .fixed => |value| try drawDigit(terminal, ui_state, state, value, DigitKind.fixed, gp),
        .empty => try drawDigit(terminal, ui_state, state, 0, DigitKind.user, gp),
        .value => |value| try drawDigit(terminal, ui_state, state, value, DigitKind.user, gp),
        .notes => |notes| try drawNotes(terminal, ui_state, state, notes, gp),
    }
}

const DigitKind = enum { fixed, user };

fn drawDigit(terminal: *Terminal, ui_state: UiState, state: *GameState, value: core.Value, kind: DigitKind, gp: GridPosition) !void {
    const digit = switch (value) {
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

    const cell_state = CellState{
        .cursor = gp.row == ui_state.cursor.row and gp.col == ui_state.cursor.col,
        .match = isMatch(ui_state.selected, value),
        .conflict = state.hasConflict(value, gp),
        .is_fixed = kind == .fixed,
        .is_notes = false,
        ._ = 0,
    };

    try terminal.setfg(cell_state.toColor());

    const tp = gptotp(ui_state, gp);
    for (0..digit.len) |i| {
        const string = digit[i];
        try terminal.move(tp.row + @as(u16, @intCast(i)), tp.col);
        try terminal.write(string);
    }
}

fn drawNotes(terminal: *Terminal, ui_state: UiState, state: *GameState, notes: u9, gp: GridPosition) !void {
    const tp = gptotp(ui_state, gp);

    var cell_state = CellState{
        .cursor = gp.row == ui_state.cursor.row and gp.col == ui_state.cursor.col,
        .is_fixed = false,
        .is_notes = true,
        ._ = 0,
    };

    for (0..9) |i| {
        if ((notes >> @as(u4, @intCast(i))) & 1 != 1) continue;
        const row_offset = @as(u16, @intCast(i)) / 3;
        const col_offset = 1 + @as(u16, @intCast(i)) % 3 * 2;
        const value: core.Value = @intCast(i + 1);
        cell_state.conflict = state.hasConflict(value, gp);
        cell_state.match = isMatch(ui_state.selected, value);
        try terminal.setfg(cell_state.toColor());
        try terminal.move(tp.row + row_offset, tp.col + col_offset);
        try terminal.fmtWrite("{d}", .{value});
    }
}

fn isMatch(selected: Cell, value: core.Value) bool {
    return switch (selected) {
        .fixed => |v| v == value,
        .value => |v| v == value,
        else => false,
    };
}
