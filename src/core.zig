const std = @import("std");
const Random = std.Random;

pub const Difficulty = enum(usize) {
    easy = 54,
    medium = 63,
    hard = 72,
};

pub const GameError = error{
    InvalidValue,
};

pub const Cell = packed struct(u16) {
    notes: u9 = 0,
    value: u4 = 0,
    is_fixed: bool = true,
    _pad: u2 = 0,
};

const FillCheckCell = u9;

const FillChecker = struct {
    boxes: [boxes]FillCheckCell,
    rows: [board_size]FillCheckCell,
    cols: [board_size]FillCheckCell,

    pub fn init() FillChecker {
        return FillChecker{
            .boxes = @splat(0),
            .rows = @splat(0),
            .cols = @splat(0),
        };
    }

    pub fn set(checker: *FillChecker, row: u16, col: u16, value: u4) void {
        const flag = vtof(value);
        const box = rctobi(row, col);
        checker.boxes[box] |= flag;
        checker.rows[row] |= flag;
        checker.cols[col] |= flag;
    }

    pub fn unset(checker: *FillChecker, row: u16, col: u16, value: u4) void {
        const flag = vtof(value);
        const box = rctobi(row, col);
        checker.boxes[box] &= ~flag;
        checker.rows[row] &= ~flag;
        checker.cols[col] &= ~flag;
    }

    pub fn check(checker: *FillChecker, row: u16, col: u16, value: u4) bool {
        const flag = vtof(value);
        const box = rctobi(row, col);
        const is_occupied =
            checker.boxes[box] & flag == flag or
            checker.rows[row] & flag == flag or
            checker.cols[col] & flag == flag;
        return is_occupied;
    }
};

const max_value = 9;
const box_size = 3;
const box_cells = box_size * box_size;
const boxes_per_side = 3;
const boxes = boxes_per_side * boxes_per_side;
const board_size = box_size * boxes_per_side;

/// Convert row + column to index.
fn rctoi(row: u16, col: u16) usize {
    return row * board_size + col;
}

/// Convert index to row + column.
fn itorc(i: usize) struct { row: u16, col: u16 } {
    return .{
        .row = @intCast(i / board_size),
        .col = @intCast(i % board_size),
    };
}

/// Convert row + column to box index.
fn rctobi(row: u16, col: u16) usize {
    return row / box_size * boxes_per_side + col / box_size;
}

/// Convert a value to its bit flag.
fn vtof(value: u4) u9 {
    return @as(u9, 1) << (value - 1);
}

pub const Board = struct {
    cells: [board_size * board_size]Cell,

    pub fn init() Board {
        return Board{ .cells = @splat(.{}) };
    }

    pub fn cell(board: *Board, row: u16, col: u16) *Cell {
        const i = rctoi(row, col);
        return &board.cells[i];
    }
};

pub fn generateGame(board: *Board, seed: u64, difficulty: Difficulty) void {
    var rng = Random.DefaultPrng.init(seed);
    const random = rng.random();
    var fill_checker = FillChecker.init();
    const filled = fill(&random, &fill_checker, board, 0);
    std.debug.assert(filled);
    clearCells(&random, board, difficulty);
}

const cell_values = [box_cells]u4{ 1, 2, 3, 4, 5, 6, 7, 8, 9 };

fn fill(random: *const Random, fill_checker: *FillChecker, board: *Board, cell_index: usize) bool {
    if (cell_index == board_size * board_size) return true;

    var values: [box_cells]u4 = undefined;
    @memcpy(&values, &cell_values);
    random.shuffle(u4, &values);

    const c = itorc(cell_index);

    for (values) |value| {
        if (fill_checker.check(c.row, c.col, value)) continue;

        board.cells[cell_index].value = value;
        fill_checker.set(c.row, c.col, value);

        const next_filled = fill(random, fill_checker, board, cell_index + 1);
        if (next_filled) return true;

        fill_checker.unset(c.row, c.col, value);
    }

    board.cells[cell_index].value = 0;
    return false;
}

fn clearCells(random: *const Random, board: *Board, difficulty: Difficulty) void {
    const max = @backingInt(difficulty);
    var cleared: usize = 0;

    while (cleared <= max) {
        const i = random.uintLessThan(usize, board.cells.len);
        const cell = &board.cells[i];
        if (cell.value == 0) continue;
        cell.value = 0;
        cell.is_fixed = false;
        cleared += 1;
    }
}
