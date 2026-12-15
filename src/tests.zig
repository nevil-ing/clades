//! Biophysical verification suite for `clades`.
//!
//! Proves core invariants before any GUI or ecosystem integration:
//!   1. Double-buffered gap-junction charge conservation & bond-order independence.
//!   2. Passive ATP diffusion conservation from `gut` to starving neighbor.
//!   3. Directed chemical synapse delay, excitation, and hyperpolarizing inhibition.
//!   4. Spontaneous anti-phase CPG pacemaker oscillation (zero external timer).
//!   5. Honest rowboat torque math (right muscle -> +torque -> left turn).
//!   6. Emergent chemotaxis toward left scent & unilateral blindness on sensor loss.
//!   7. Emergent flank pain flinch away from left bite + dermal armor absorption.
//!   8. ATP-driven bioelectric wound regeneration restoring lost sensory function.
//!   9. Deterministic replay across all 5 starter body archetypes.

const std = @import("std");
const clades = @import("clades");
const cell = clades.cell;
const sig = clades.signaling;
const bio = clades.bioelectrics;
const loco = clades.locomotion;
const body = clades.body;
const clade = clades.clade;

const dt: f32 = 1.0 / 60.0;

test "bioelectrics: passive gap junction conserves voltage and is order-independent" {
    const gpa = std.testing.allocator;
    var a = try cell.CellBuffers.init(gpa, 2);
    defer a.deinit(gpa);
    _ = try a.addCell(.{ .name = "c0", .kind = .stem, .region = .core, .local_x = 0, .local_y = 0, .initial_v = 1.0 });
    _ = try a.addCell(.{ .name = "c1", .kind = .stem, .region = .core, .local_x = 1, .local_y = 0, .initial_v = 0.0 });

    const fwd = [_]sig.GapJunction{.{ .a = 0, .b = 1, .g_v = 1.0, .g_atp = 0.0 }};
    const rev = [_]sig.GapJunction{.{ .a = 1, .b = 0, .g_v = 1.0, .g_atp = 0.0 }};

    a.clearScratch();
    bio.stepGapJunctions(a.v_m[0..2], a.atp[0..2], a.alive[0..2], &fwd, a.dv[0..2], a.datp[0..2]);
    const v0_fwd = a.v_m[0] + 0.1 * a.dv[0];
    const v1_fwd = a.v_m[1] + 0.1 * a.dv[1];

    try std.testing.expectApproxEqAbs(@as(f32, 0.9), v0_fwd, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.1), v1_fwd, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), v0_fwd + v1_fwd, 1e-6);

    a.clearScratch();
    bio.stepGapJunctions(a.v_m[0..2], a.atp[0..2], a.alive[0..2], &rev, a.dv[0..2], a.datp[0..2]);
    const v0_rev = a.v_m[0] + 0.1 * a.dv[0];
    const v1_rev = a.v_m[1] + 0.1 * a.dv[1];

    try std.testing.expectEqual(v0_fwd, v0_rev);
    try std.testing.expectEqual(v1_fwd, v1_rev);
}

test "bioelectrics: ATP diffuses conservatively from gut to starving muscle" {
    const gpa = std.testing.allocator;
    var c = try cell.CellBuffers.init(gpa, 2);
    defer c.deinit(gpa);
    _ = try c.addCell(.{ .name = "gut", .kind = .gut, .region = .core, .local_x = 0, .local_y = 0, .initial_atp = 1.8 });
    _ = try c.addCell(.{ .name = "mus", .kind = .muscle, .region = .core, .local_x = 1, .local_y = 0, .initial_atp = 0.2 });

    const before = c.totalAtp();
    const bonds = [_]sig.GapJunction{.{ .a = 0, .b = 1, .g_v = 0.0, .g_atp = 1.0 }};
    c.clearScratch();
    bio.stepGapJunctions(c.v_m[0..2], c.atp[0..2], c.alive[0..2], &bonds, c.dv[0..2], c.datp[0..2]);
    c.atp[0] += 0.1 * c.datp[0];
    c.atp[1] += 0.1 * c.datp[1];

    try std.testing.expect(c.atp[1] > 0.2);
    try std.testing.expect(c.atp[0] < 1.8);
    try std.testing.expectApproxEqAbs(before, c.totalAtp(), 1e-5);
}

test "signaling: chemical synapses are directional and support excitation and inhibition" {
    const gpa = std.testing.allocator;
    var c = try cell.CellBuffers.init(gpa, 3);
    defer c.deinit(gpa);
    _ = try c.addCell(.{ .name = "pre", .kind = .nerve, .region = .head, .local_x = 0, .local_y = 0 });
    _ = try c.addCell(.{ .name = "exc", .kind = .nerve, .region = .core, .local_x = -1, .local_y = 1 });
    _ = try c.addCell(.{ .name = "inh", .kind = .nerve, .region = .core, .local_x = -1, .local_y = -1 });

    // Depolarize presynaptic cell and elevate its Ca2+ above vesicle threshold.
    c.v_m[0] = 0.65;
    c.ca[0] = 0.9;
    var net = try sig.SignalingNet.init(gpa, 1, 2);
    defer net.deinit(gpa);
    try net.addSynapse(.{ .pre = 0, .post = 1, .weight = 3.0 });
    try net.addSynapse(.{ .pre = 0, .post = 2, .weight = -3.0 });

    c.clearScratch();
    bio.stepChemicalSynapses(c.v_m[0..3], c.ca[0..3], c.alive[0..3], net.activeSynapses(), net.activeCleft(), c.dv[0..3], dt);

    // Directionality: presynaptic cell receives no back-current.
    try std.testing.expectEqual(@as(f32, 0.0), c.dv[0]);
    try std.testing.expect(c.dv[1] > 0.0);
    try std.testing.expect(c.dv[2] < 0.0);
}

test "pacemaker: mutually inhibitory CPG cells oscillate spontaneously in anti-phase" {
    const gpa = std.testing.allocator;
    var c = try cell.CellBuffers.init(gpa, 2);
    defer c.deinit(gpa);
    _ = try c.addCell(.{ .name = "cpg_L", .kind = .pacemaker, .region = .core, .local_x = 0, .local_y = 1, .initial_v = 0.45 });
    c.ca[0] = 0.20;
    _ = try c.addCell(.{ .name = "cpg_R", .kind = .pacemaker, .region = .core, .local_x = 0, .local_y = -1, .initial_v = -0.55 });

    var net = try sig.SignalingNet.init(gpa, 1, 2);
    defer net.deinit(gpa);
    try net.addSynapse(.{ .pre = 0, .post = 1, .weight = -6.5, .release_rate = 10.0, .clear_rate = 7.0 });
    try net.addSynapse(.{ .pre = 1, .post = 0, .weight = -6.5, .release_rate = 10.0, .clear_rate = 7.0 });

    const zero_stim = [_]f32{ 0, 0 };
    var l_led: u32 = 0;
    var r_led: u32 = 0;
    var flips: u32 = 0;
    var prev_sign: i8 = 0;

    for (0..600) |_| {
        c.clearScratch();
        bio.stepChemicalSynapses(c.v_m[0..2], c.ca[0..2], c.alive[0..2], net.activeSynapses(), net.activeCleft(), c.dv[0..2], dt);
        bio.stepIonsAndVoltage(&c, &zero_stim, 0.0, dt);
        const diff = c.v_m[0] - c.v_m[1];
        const sign: i8 = if (diff > 0.05) 1 else if (diff < -0.05) -1 else prev_sign;
        if (sign > 0) l_led += 1 else if (sign < 0) r_led += 1;
        if (prev_sign != 0 and sign != prev_sign) flips += 1;
        prev_sign = sign;
    }

    try std.testing.expect(l_led > 50 and r_led > 50);
    try std.testing.expect(flips >= 2);
}

test "locomotion: right-side muscle thrust yields positive torque (turns left)" {
    const gpa = std.testing.allocator;
    var c = try cell.CellBuffers.init(gpa, 2);
    defer c.deinit(gpa);
    _ = try c.addCell(.{ .name = "left_leg", .kind = .muscle, .region = .core, .local_x = 0, .local_y = 5.0, .initial_v = -0.60 });
    _ = try c.addCell(.{ .name = "right_leg", .kind = .muscle, .region = .core, .local_x = 0, .local_y = -5.0, .initial_v = 0.85 });
    c.ca[1] = 0.9;

    const w = loco.computeWrench(&c, dt);
    try std.testing.expect(w.fx_body > 0.0);
    try std.testing.expect(w.torque > 0.0);
    try std.testing.expect(w.atp_spent > 0.0);
}

test "chemotaxis: left scent steers tetrapod left and sensor loss disables turning" {
    const gpa = std.testing.allocator;
    const left_scent = [_]clade.ScentSource{.{ .x = 12.0, .y = 18.0, .strength = 1.6, .radius = 22.0 }};

    // Intact organism turns left (positive heading) toward the scent.
    var intact = try clade.Organism.init(gpa, .tetrapod);
    defer intact.deinit(gpa);
    for (0..90) |_| intact.step(dt, &left_scent, 0.5);
    try std.testing.expect(intact.pose.heading > 0.15);

    // Same organism with its left sensor destroyed cannot detect the left plume
    // as strongly and turns significantly less toward the left.
    var blinded = try clade.Organism.init(gpa, .tetrapod);
    defer blinded.deinit(gpa);
    _ = blinded.biteCell(blinded.landmarks.sensor_l.?, 2.0);
    try std.testing.expect(!blinded.cells.alive[blinded.landmarks.sensor_l.?]);
    for (0..90) |_| blinded.step(dt, &left_scent, 0.5);
    try std.testing.expect(intact.pose.heading > blinded.pose.heading + 0.15);
}

test "reflex: biting left flank skin absorbs armor and triggers rightward escape torque" {
    const gpa = std.testing.allocator;
    var org = try clade.Organism.init(gpa, .tetrapod);
    defer org.deinit(gpa);
    const skin_l = org.landmarks.skin_l.?;

    // Let initial CPG settle symmetrically, then deliver a non-lethal flank bite.
    for (0..10) |_| org.step(dt, &.{}, 0.5);
    const dmg = org.biteCell(skin_l, 0.40);

    // Dermal armor (0.55) absorbs over half the raw blow.
    try std.testing.expectApproxEqAbs(@as(f32, 0.18), dmg, 1e-4);
    try std.testing.expect(org.cells.alive[skin_l]);
    try std.testing.expect(org.cells.v_m[skin_l] > 0.8);

    // Over the next few ticks, ipsilateral left muscles fire and right muscles
    // are inhibited, producing strong negative torque (turning RIGHT away from bite).
    var min_torque: f32 = 0.0;
    for (0..25) |_| {
        org.step(dt, &.{}, 0.5);
        min_torque = @min(min_torque, org.last_wrench.torque);
    }
    try std.testing.expect(min_torque < -20.0);
    try std.testing.expect(org.pose.heading < -0.10);
}

test "regeneration: destroyed sensor regrows using neighbor ATP and restores function" {
    const gpa = std.testing.allocator;
    var org = try clade.Organism.init(gpa, .tetrapod);
    defer org.deinit(gpa);
    const sl = org.landmarks.sensor_l.?;

    _ = org.biteCell(sl, 2.0);
    try std.testing.expect(!org.cells.alive[sl]);
    try std.testing.expectEqual(@as(f32, 0.0), org.cells.regrow[sl]);

    // Step with zero food so we verify regeneration drains real intracellular ATP.
    const atp_before = org.cells.totalAtp();
    var revived = false;
    for (0..240) |_| {
        org.step(dt, &.{}, 0.0);
        if (org.cells.alive[sl]) {
            revived = true;
            break;
        }
    }
    try std.testing.expect(revived);
    try std.testing.expect(org.cells.hp[sl] > 0.5);
    try std.testing.expect(org.cells.totalAtp() < atp_before);
}

test "archetypes: all 5 body plans run deterministically" {
    const gpa = std.testing.allocator;
    const scents = [_]clade.ScentSource{.{ .x = 18.0, .y = 10.0, .strength = 1.2, .radius = 25.0 }};

    for (std.enums.values(body.Archetype)) |arch| {
        var a = try clade.Organism.init(gpa, arch);
        defer a.deinit(gpa);
        var b = try clade.Organism.init(gpa, arch);
        defer b.deinit(gpa);

        for (0..60) |_| {
            a.step(dt, &scents, 0.4);
            b.step(dt, &scents, 0.4);
        }
        try std.testing.expectEqual(a.tick, b.tick);
        try std.testing.expectEqual(a.pose.x, b.pose.x);
        try std.testing.expectEqual(a.pose.y, b.pose.y);
        try std.testing.expectEqual(a.pose.heading, b.pose.heading);
        try std.testing.expectEqualSlices(f32, a.cells.v_m[0..a.cells.count], b.cells.v_m[0..b.cells.count]);
    }
}
