const std = @import("std");
const core = @import("core");

test "each box has 9 cells" {
    var total: u81 = 0;

    for (core.units.boxes) |b| {
        try std.testing.expectEqual(9, @popCount(b));
        total |= b;
    }

    try std.testing.expectEqual(std.math.maxInt(u81), total);
}
