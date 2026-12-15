const std = @import("std");
const clades = @import("clades");
const body = clades.body;
const clade = clades.clade;

const usage =
    \\usage: clades [--body NAME] [--ticks N]
    \\  --body NAME   zygote | proto_worm | tetrapod (default) | stalker | hauler
    \\  --ticks N     ticks per scenario at 60 Hz (default 90)
    \\
;

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var archetype: body.Archetype = .tetrapod;
    var ticks: usize = 90;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "--body") and i + 1 < args.len) {
            i += 1;
            archetype = body.Archetype.fromName(args[i]) orelse {
                std.debug.print("unknown body archetype: '{s}'\n{s}", .{ args[i], usage });
                return;
            };
        } else if (std.mem.eql(u8, a, "--ticks") and i + 1 < args.len) {
            i += 1;
            ticks = try std.fmt.parseInt(usize, args[i], 10);
        } else {
            std.debug.print("{s}", .{usage});
            return;
        }
    }

    const dt: f32 = 1.0 / 60.0;

    std.debug.print("\n=== CLADES :: Bioelectric Organism Harness ===\n", .{});
    std.debug.print("Archetype: {s} | Fixed step: 60 Hz | Ticks per scenario: {d}\n\n", .{ @tagName(archetype), ticks });

    // ------------------------------------------------------------------
    // Scenario 1: Anatomy overview + Chemotaxis toward a left-side scent
    // ------------------------------------------------------------------
    var org = try clade.Organism.init(gpa, archetype);
    defer org.deinit(gpa);

    printAnatomy(&org);

    const left_scent = [_]clade.ScentSource{
        .{ .x = 12.0, .y = 18.0, .strength = 1.6, .radius = 22.0 },
    };

    std.debug.print("\n[Scenario 1] Scent plume on LEFT (+x=12, +y=18) -> emergent chemotaxis:\n", .{});
    const sample_every = @max(@as(usize, 1), ticks / 5);
    for (0..ticks) |t| {
        org.step(dt, &left_scent, 0.5);
        if ((t + 1) % sample_every == 0 or t == 0 or t + 1 == ticks) {
            const deg = org.pose.heading * 180.0 / std.math.pi;
            std.debug.print(
                "  tick {d:>4} | pos=({d:>6.2}, {d:>6.2}) | heading={d:>6.1} deg | F_x={d:>5.1} | tau={d:>7.1} | alive={d}/{d} | ATP={d:.2}\n",
                .{
                    org.tick,
                    org.pose.x,
                    org.pose.y,
                    deg,
                    org.last_wrench.fx_body,
                    org.last_wrench.torque,
                    org.cells.aliveCount(),
                    org.cells.count,
                    org.cells.totalAtp(),
                },
            );
        }
    }
    printLiveCells(&org);

    // ------------------------------------------------------------------
    // Scenario 2: Flank bite -> dermal armor + emergent rightward flinch
    // ------------------------------------------------------------------
    if (org.landmarks.skin_l) |skin_l| {
        var flinch = try clade.Organism.init(gpa, archetype);
        defer flinch.deinit(gpa);
        for (0..10) |_| flinch.step(dt, &.{}, 0.5);
        const eff_dmg = flinch.biteCell(skin_l, 0.40);
        std.debug.print(
            "\n[Scenario 2] Bite on LEFT flank '{s}' (raw=0.40 -> post-armor={d:.2}, V_m={d:.2}):\n",
            .{ flinch.cells.name[skin_l], eff_dmg, flinch.cells.v_m[skin_l] },
        );
        for (0..25) |t| {
            flinch.step(dt, &.{}, 0.5);
            if (t == 0 or t == 4 or t == 9 or t == 24) {
                const deg = flinch.pose.heading * 180.0 / std.math.pi;
                std.debug.print(
                    "  +{d:>2} ticks | heading={d:>6.1} deg (negative = RIGHT away from bite) | tau={d:>7.1} | alarm_gland={d:.3}\n",
                    .{ t + 1, deg, flinch.last_wrench.torque, flinch.last_secretion },
                );
            }
        }
    }

    // ------------------------------------------------------------------
    // Scenario 3: Destroy left sensor -> watch ATP-funded bioelectric regrowth
    // ------------------------------------------------------------------
    if (org.landmarks.sensor_l) |sl| {
        var regen = try clade.Organism.init(gpa, archetype);
        defer regen.deinit(gpa);
        _ = regen.biteCell(sl, 2.0);
        const atp_start = regen.cells.totalAtp();
        std.debug.print("\n[Scenario 3] Severed '{s}' -> ATP-driven bioelectric regeneration:\n", .{regen.cells.name[sl]});
        for (0..240) |t| {
            regen.step(dt, &.{}, 0.0);
            if (t == 0 or t == 59 or t == 119 or regen.cells.alive[sl]) {
                std.debug.print(
                    "  tick {d:>3} | alive={any:<5} | regrow={d:>4.0}% | hp={d:.2} | organism ATP={d:.2} (delta {d:.2})\n",
                    .{
                        regen.tick,
                        regen.cells.alive[sl],
                        regen.cells.regrow[sl] * 100.0,
                        regen.cells.hp[sl],
                        regen.cells.totalAtp(),
                        regen.cells.totalAtp() - atp_start,
                    },
                );
                if (regen.cells.alive[sl]) break;
            }
        }
    }
    std.debug.print("\n", .{});
}

fn printAnatomy(org: *const clade.Organism) void {
    std.debug.print(
        "Cells: {d} | Gap Junctions: {d} | Chemical Synapses: {d} | Mass: {d:.2} | Inertia: {d:.1}\n",
        .{ org.cells.count, org.net.junction_count, org.net.synapse_count, org.pose.mass, org.pose.inertia },
    );
    std.debug.print("  idx | name         | kind      | region |   local (x, y)   | V_rest | armor | thrust\n", .{});
    std.debug.print("  ----+--------------+-----------+--------+------------------+--------+-------+-------\n", .{});
    for (0..org.cells.count) |i| {
        const cfg = org.cells.config[i];
        std.debug.print(
            "  {d:>3} | {s:<12} | {s:<9} | {s:<6} | ({d:>5.1}, {d:>5.1})   | {d:>6.2} | {d:>5.2} | {d:>6.1}\n",
            .{
                i,
                org.cells.name[i],
                org.cells.kind[i].label(),
                @tagName(org.cells.region[i]),
                org.cells.local_x[i],
                org.cells.local_y[i],
                cfg.v_rest,
                cfg.armor,
                cfg.thrust_gain,
            },
        );
    }
}

fn printLiveCells(org: *const clade.Organism) void {
    std.debug.print("\n  Live cell snapshot at tick {d}:\n", .{org.tick});
    std.debug.print("  name         | stim  |  Na+  |   K+  |  V_m   |  Ca2+ |  ATP  |  HP\n", .{});
    std.debug.print("  -------------+-------+-------+-------+--------+-------+-------+-----\n", .{});
    for (0..org.cells.count) |i| {
        std.debug.print(
            "  {s:<12} | {d:>5.2} | {d:>5.2} | {d:>5.2} | {d:>6.2} | {d:>5.2} | {d:>5.2} | {d:.2}\n",
            .{
                org.cells.name[i],
                org.stimuli[i],
                org.cells.na[i],
                org.cells.k[i],
                org.cells.v_m[i],
                org.cells.ca[i],
                org.cells.atp[i],
                org.cells.hp[i],
            },
        );
    }
}
