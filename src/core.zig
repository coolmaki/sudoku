const std = @import("std");
const Allocator = std.mem.Allocator;
const Random = std.Random;

// ------------------------------------------------------------
// types
// ------------------------------------------------------------

pub const Value = u4;
pub const Row = u16;
pub const Col = u16;
pub const ValuesMask = u9;
pub const CellsMask = u81;
pub const CellGridPosition = struct { row: u16, col: u16 };
pub const CellPosition = union(enum) { i: usize, grid: CellGridPosition };

pub const SetFixedEvent = struct { value: Value, position: CellPosition };
pub const ClearFixedEvent = struct { position: CellPosition };
pub const SetValueEvent = struct { value: Value, position: CellPosition };
pub const ClearValueEvent = struct { position: CellPosition };
pub const ToggleNoteEvent = struct { value: Value, position: CellPosition };

pub const Event = union(enum) {
    set_fixed: SetFixedEvent,
    clear_fixed: ClearFixedEvent,
    set_value: SetValueEvent,
    clear_value: ClearValueEvent,
    toggle_note: ToggleNoteEvent,
};

pub const Difficulty = enum(usize) {
    easy = 40,
    medium = 50,
    hard = 60,
    extreme = 70,
};

pub const Cell = union(enum) {
    fixed: Value,
    empty,
    value: Value,
    notes: ValuesMask,
};

// ------------------------------------------------------------
// state
// ------------------------------------------------------------

const Units = struct {
    rows: [9]CellsMask,
    cols: [9]CellsMask,
    boxes: [9]CellsMask,
};

pub const units = block: {
    var u = Units{
        .rows = @splat(0),
        .cols = @splat(0),
        .boxes = @splat(0),
    };

    for (0..81) |i| {
        const m = @as(CellsMask, 1) << i;
        u.rows[i / 9] |= m;
        u.cols[i % 9] |= m;
        u.boxes[(i / 27 * 3 + (i % 9) / 3)] |= m;
    }

    break :block u;
};

pub const State = struct {
    allocator: Allocator,
    history: std.ArrayList(Event),
    data: [81]Cell,
    values: [9]CellsMask,
    conflicts: CellsMask,
    solved: u9,

    pub fn init(allocator: Allocator) State {
        return State{
            .allocator = allocator,
            .history = .empty,
            .data = @splat(.empty),
            .values = @splat(0),
            .conflicts = 0,
            .solved = 0,
        };
    }

    pub fn deinit(state: *State) void {
        state.history.deinit(state.allocator);
        state.* = undefined;
    }

    pub fn apply(state: *State, e: Event) void {
        switch (e) {
            .set_fixed => |ev| setFixed(state, ev),
            .clear_fixed => |ev| clearFixed(state, ev),
            .set_value => |ev| setValue(state, ev),
            .clear_value => |ev| clearValue(state, ev),
            .toggle_note => |ev| toggleNote(state, ev),
        }

        // ------------------------------------------------------------
        // calculate state
        // ------------------------------------------------------------

        var conflicts: CellsMask = 0;
        var solved: ValuesMask = 0;

        for (state.values, 0..) |value_mask, i| {
            if (@popCount(value_mask) == 9) solved |= (@as(u9, 1) << @as(u4, @intCast(i)));
            for (units.rows ++ units.cols ++ units.boxes) |unit| {
                const m = unit & value_mask;
                if (@popCount(m) > 1) conflicts |= m;
            }
        }

        state.conflicts = conflicts;
        state.solved = solved;
    }

    pub fn getCell(state: *State, position: CellGridPosition) Cell {
        const i = getCellIndex(.{ .grid = position });
        return state.data[i];
    }

    pub fn hasConflict(state: *State, value: u4, gp: CellGridPosition) bool {
        if (value == 0) return false;
        const peers = peersOf(.{ .grid = gp });
        return peers & state.values[value - 1] & peers != 0;
    }
};

fn setFixed(state: *State, e: SetFixedEvent) void {
    const i = getCellIndex(e.position);
    const cell = state.data[i];

    const mask = bit(i);
    state.data[i] = .{ .fixed = e.value };
    state.values[e.value - 1] |= mask;

    const value = switch (cell) {
        .fixed => |value| value,
        else => 0,
    };

    if (value > 0) state.values[value - 1] &= ~mask;
}

fn clearFixed(state: *State, e: ClearFixedEvent) void {
    const i = getCellIndex(e.position);
    const cell = state.data[i];
    const value = switch (cell) {
        .fixed => |value| value,
        else => 0,
    };

    if (value == 0) return;

    const mask = bit(i);
    state.data[i] = .empty;
    state.values[value - 1] &= ~mask;
}

fn setValue(state: *State, e: SetValueEvent) void {
    const i = getCellIndex(e.position);
    const cell = state.data[i];

    const mask = bit(i);
    state.data[i] = .{ .value = e.value };
    state.values[e.value - 1] |= mask;

    const value = switch (cell) {
        .value => |value| value,
        else => 0,
    };

    if (value > 0) state.values[value - 1] &= ~mask;
}

fn clearValue(state: *State, e: ClearValueEvent) void {
    const i = getCellIndex(e.position);
    const cell = state.data[i];
    const value = switch (cell) {
        .value => |value| value,
        else => 0,
    };

    if (value == 0) return;

    const mask = bit(i);
    state.data[i] = .empty;
    state.values[value - 1] &= ~mask;
}

fn toggleNote(state: *State, e: ToggleNoteEvent) void {
    const i = getCellIndex(e.position);
    const cell = state.data[i];
    const value: u9 = @as(u9, 1) << (e.value - 1);
    switch (cell) {
        .fixed => {},
        .empty => state.data[i] = .{ .notes = value },
        .value => state.data[i] = .{ .notes = value },
        .notes => |notes| state.data[i] = .{ .notes = notes ^ value },
    }
}

// ------------------------------------------------------------
// functions
// ------------------------------------------------------------

fn getCellIndex(position: CellPosition) usize {
    return switch (position) {
        .i => |i| i,
        .grid => |grid| @ctz(units.rows[grid.row] & units.cols[grid.col]),
    };
}

fn bit(i: usize) CellsMask {
    return @as(CellsMask, 1) << @as(u7, @intCast(i));
}

fn peersOf(position: CellPosition) CellsMask {
    const i = switch (position) {
        .i => |value| value,
        .grid => |value| value.row * 9 + value.col,
    };

    const grid = switch (position) {
        .i => |value| CellGridPosition{
            .row = @as(u16, @intCast(value)) / 9,
            .col = @as(u16, @intCast(value)) % 9,
        },
        .grid => |value| value,
    };

    const box = (grid.row / 3) * 3 + grid.col / 3;

    const mask = bit(i);
    const r = units.rows[grid.row];
    const c = units.cols[grid.col];
    const b = units.boxes[box];
    return (r | c | b) & ~mask;
}

// ------------------------------------------------------------
// game generation
// ------------------------------------------------------------

pub fn generateGame(state: *State, seed: u64, difficulty: Difficulty) void {
    var rng = Random.DefaultPrng.init(seed);
    const random = rng.random();
    const filled = fill(&random, state, 0);
    std.debug.assert(filled);
    clearCells(&random, state, difficulty);
}

const values_n: u4 = @clz((@as(ValuesMask, 0)));
const cells_n: u7 = @clz(@as(CellsMask, 0));
const cell_values = [values_n]Value{ 1, 2, 3, 4, 5, 6, 7, 8, 9 };

fn fill(random: *const Random, state: *State, i: usize) bool {
    if (i == cells_n) return true;

    var values: [values_n]Value = undefined;
    @memcpy(&values, &cell_values);
    random.shuffle(Value, &values);

    for (values) |value| {
        const exists = state.values[value - 1] & peersOf(.{ .i = i }) > 0;
        if (exists) continue;

        const set_fixed = SetFixedEvent{ .value = value, .position = .{ .i = i } };
        state.apply(.{ .set_fixed = set_fixed });

        const next_filled = fill(random, state, i + 1);
        if (next_filled) return true;

        const clear_fixed = ClearFixedEvent{ .position = .{ .i = i } };
        state.apply(.{ .clear_fixed = clear_fixed });
    }

    return false;
}

fn clearCells(random: *const Random, state: *State, difficulty: Difficulty) void {
    const max = @backingInt(difficulty);
    var cleared: usize = 0;

    while (cleared <= max) {
        const i = random.uintLessThan(usize, state.data.len);

        const is_empty = switch (state.data[i]) {
            .empty => true,
            else => false,
        };

        if (is_empty) continue;

        const clear_fixed = ClearFixedEvent{ .position = .{ .i = i } };
        state.apply(.{ .clear_fixed = clear_fixed });
        cleared += 1;
    }
}
