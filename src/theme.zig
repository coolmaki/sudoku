const std = @import("std");
const types = @import("types.zig");
const Color = types.Color;

pub const ColorPalette = struct {
    background: Color,
    foreground: Color,
    bold: Color,
    selection_background: Color,
    selected_text: Color,
    cursor: Color,
    cursor_text: Color,
    cursor_guide: Color,
    ansi_0: Color,
    ansi_1: Color,
    ansi_2: Color,
    ansi_3: Color,
    ansi_4: Color,
    ansi_5: Color,
    ansi_6: Color,
    ansi_7: Color,
    ansi_8: Color,
    ansi_9: Color,
    ansi_10: Color,
    ansi_11: Color,
    ansi_12: Color,
    ansi_13: Color,
    ansi_14: Color,
    ansi_15: Color,
    link_color: Color,
    badge_color: Color,
};

pub const Theme = enum {
    github_dark,
    monsoon_mesa,
};

pub fn getThemePalette(theme: Theme) *const ColorPalette {
    return switch (theme) {
        .github_dark => &github_dark,
        .monsoon_mesa => &monsoon_mesa,
    };
}

// ------------------------------------------------------------
// themes
// ------------------------------------------------------------

const github_dark = ColorPalette{
    .background = hex("#101216"),
    .foreground = hex("#8b949e"),
    .bold = hex("#c9d1d9"),
    .selection_background = hex("#3b5070"),
    .selected_text = hex("#ffffff"),
    .cursor = hex("#c9d1d9"),
    .cursor_text = hex("#101216"),
    .cursor_guide = hex("#b3ecff"),
    .ansi_0 = hex("#000000"),
    .ansi_1 = hex("#f78166"),
    .ansi_2 = hex("#56d364"),
    .ansi_3 = hex("#e3b341"),
    .ansi_4 = hex("#6ca4f8"),
    .ansi_5 = hex("#db61a2"),
    .ansi_6 = hex("#2b7489"),
    .ansi_7 = hex("#ffffff"),
    .ansi_8 = hex("#4d4d4d"),
    .ansi_9 = hex("#f78166"),
    .ansi_10 = hex("#56d364"),
    .ansi_11 = hex("#e3b341"),
    .ansi_12 = hex("#6ca4f8"),
    .ansi_13 = hex("#db61a2"),
    .ansi_14 = hex("#2b7489"),
    .ansi_15 = hex("#ffffff"),
    .link_color = hex("#58a6ff"),
    .badge_color = hex("#388bfd"),
};

const monsoon_mesa = ColorPalette{
    .background = hex("#164b58"),
    .foreground = hex("#f8f1df"),
    .bold = hex("#8ee2dc"),
    .selection_background = hex("#356873"),
    .selected_text = hex("#fffbed"),
    .cursor = hex("#f4c96a"),
    .cursor_text = hex("#164b58"),
    .cursor_guide = hex("#b3ecff"),
    .ansi_0 = hex("#d0d8d6"),
    .ansi_1 = hex("#f7a18d"),
    .ansi_2 = hex("#98d9ac"),
    .ansi_3 = hex("#f0d278"),
    .ansi_4 = hex("#a7d1ef"),
    .ansi_5 = hex("#dfb1dc"),
    .ansi_6 = hex("#9ae1de"),
    .ansi_7 = hex("#f8f1df"),
    .ansi_8 = hex("#dee4e2"),
    .ansi_9 = hex("#fbb7a6"),
    .ansi_10 = hex("#afe3bc"),
    .ansi_11 = hex("#f7e097"),
    .ansi_12 = hex("#c0def4"),
    .ansi_13 = hex("#e9c8e7"),
    .ansi_14 = hex("#b7ebe7"),
    .ansi_15 = hex("#fffdf4"),
    .link_color = hex("#58a6ff"),
    .badge_color = hex("#388bfd"),
};

// ------------------------------------------------------------
// util functions
// ------------------------------------------------------------

pub fn hex(comptime s: *const [7]u8) Color {
    @setEvalBranchQuota(10_000);
    return Color{
        .r = std.fmt.parseInt(u8, s[1..3], 16) catch @compileError("invalid hex string"),
        .g = std.fmt.parseInt(u8, s[3..5], 16) catch @compileError("invalid hex string"),
        .b = std.fmt.parseInt(u8, s[5..7], 16) catch @compileError("invalid hex string"),
    };
}

pub fn mix(a: Color, b: Color, percent: u16) Color {
    return Color{
        .r = mix_single(a.r, b.r, percent),
        .g = mix_single(a.g, b.g, percent),
        .b = mix_single(a.b, b.b, percent),
    };
}

pub fn mix_single(a: u8, b: u8, percent: u16) u8 {
    return @intCast((@as(u16, a) * (100 - percent) + @as(u16, b) * percent) / 100);
}
