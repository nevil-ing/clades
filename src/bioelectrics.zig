//! Pure, stateless cellular biophysics kernels.
//!
//! Every function operates explicitly on passed slices with zero hidden global
//! state, making ticks deterministic, order-independent, and easy to verify.

const std = @import("std");
const cell = @import("cell.zig");
const sig = @import("signaling.zig");

/// Fast branchless rational sigmoid mapping x -> (0, 1).
/// Useful when evaluating tight SIMD loops without transcendental `exp`.
pub inline fn fastSigmoid(x: f32) f32 {
    return 0.5 + 0.5 * (x / (1.0 + @abs(x)));
}

/// Smooth logistic sigmoid mapping membrane potential V_m -> (0, 1).
/// Sharp enough (`k = 8.0`, centered at `v_half = 0.05`) to give crisp
/// voltage-gated Na+/Ca2+ thresholds while staying smoothly differentiable.
pub inline fn voltageSigmoid(v_m: f32) f32 {
    return 1.0 / (1.0 + @exp(-8.0 * (v_m - 0.05)));
}

/// Passive bidirectional gap-junction diffusion (double-buffered & strictly conserved).
///
/// Reads ONLY from the previous `v_m` and `atp` slices and accumulates signed
/// currents into `dv` and `datp`:
///   flow_v   = g_v   * (V_b - V_a)   -> dv[a] += flow_v,   dv[b] -= flow_v
///   flow_atp = g_atp * (ATP_b - ATP_a) -> datp[a] += flow_atp, datp[b] -= flow_atp
///
/// Reversing bond order or swapping (a, b) yields identical results.
pub fn stepGapJunctions(
    v_m: []const f32,
    atp: []const f32,
    alive: []const bool,
    junctions: []const sig.GapJunction,
    dv: []f32,
    datp: []f32,
) void {
    for (junctions) |j| {
        const a: usize = j.a;
        const b: usize = j.b;
        if (!alive[a] or !alive[b]) continue;

        const flow_v = j.g_v * (v_m[b] - v_m[a]);
        dv[a] += flow_v;
        dv[b] -= flow_v;

        const flow_atp = j.g_atp * (atp[b] - atp[a]);
        datp[a] += flow_atp;
        datp[b] -= flow_atp;
    }
}

/// Directed, voltage- and Ca2+-gated chemical synapse update.
///
/// Active presynaptic depolarization (`v_m > -0.05`) with intracellular calcium
/// above `threshold` triggers vesicle release into `cleft[s]`. Transmitter clears
/// exponentially while driving excitatory (+) or inhibitory (-) current into `dv[post]`.
pub fn stepChemicalSynapses(
    v_m: []const f32,
    ca: []const f32,
    alive: []const bool,
    synapses: []const sig.ChemicalSynapse,
    cleft: []f32,
    dv: []f32,
    dt: f32,
) void {
    for (synapses, 0..) |s, si| {
        const pre: usize = s.pre;
        const post: usize = s.post;

        var lig = cleft[si];
        if (alive[pre] and v_m[pre] > -0.05 and ca[pre] > s.threshold) {
            lig += dt * s.release_rate * (ca[pre] - s.threshold);
        }
        lig *= @exp(-s.clear_rate * dt);
        lig = std.math.clamp(lig, 0.0, 2.0);
        cleft[si] = lig;

        if (alive[post]) {
            dv[post] += s.weight * lig;
        }
    }
}

/// Integrate Na+/K+/Ca2+ dynamics, membrane voltage V_m, ATP metabolism, and secretion.
///
/// `stimuli` holds external world drive per cell (e.g. local scent concentration
/// sampled at sensor positions). `food_intake` holds external nutrient supply
/// available to `gut` cells on this tick.
pub fn stepIonsAndVoltage(
    cells: *cell.CellBuffers,
    stimuli: []const f32,
    food_intake: f32,
    dt: f32,
) void {
    const n = cells.count;
    for (0..n) |i| {
        if (!cells.alive[i]) {
            cells.v_m[i] = 0.0;
            cells.na[i] = 0.0;
            cells.ca[i] = 0.0;
            cells.secretion[i] = 0.0;
            continue;
        }

        const cfg = cells.config[i];
        const stim = if (i < stimuli.len) stimuli[i] else 0.0;

        // 1. Excitatory sodium drive: intrinsic leak + sensory transduction + voltage-gated Na+.
        //    Voltage-gated Na+ (m_inf(V) * (E_Na - V), E_Na = +1.0) produces crisp excitable
        //    upstrokes and allows pacemaker cells to sustain nonlinear relaxation oscillations.
        const s_v = voltageSigmoid(cells.v_m[i]);
        const vg_na = cfg.na_vg_gain * s_v * @max(0.0, 1.0 - cells.v_m[i]);
        const target_na = std.math.clamp(cfg.na_drive + stim * cfg.stimulus_gain, 0.0, 3.4);
        cells.na[i] += (target_na - cells.na[i]) * @min(1.0, 16.0 * dt);

        // 2. Repolarizing potassium currents:
        //    - Resting leak pulls V_m toward v_rest.
        //    - Slow Ca2+-activated K+ channel pulls V_m toward E_K = -1.0 (hyperpolarization).
        const k_ca = cfg.ca_k_feedback * cells.ca[i];
        cells.k[i] = cfg.k_leak + k_ca;

        // 3. Membrane potential integration (gap junctions + chemical synapses + ion channels).
        const ion_current = (cells.na[i] + vg_na) - cfg.k_leak * (cells.v_m[i] - cfg.v_rest) - k_ca * (cells.v_m[i] + 1.0);
        const total_dv = cells.dv[i] + ion_current;
        cells.v_m[i] = std.math.clamp(cells.v_m[i] + dt * total_dv, -1.0, 1.0);

        // 4. Intracellular calcium second messenger (voltage-gated L-type sigmoid channel).
        const ca_target = 1.45 * s_v;
        cells.ca[i] = std.math.clamp(cells.ca[i] + dt * cfg.ca_rate * (ca_target - cells.ca[i]), 0.0, 2.0);

        // 5. Intracellular ATP balance (gap-junction diffusion + gut synthesis - upkeep).
        const synth = cfg.atp_synthesis * food_intake;
        const activity_burn = cfg.atp_burn * (1.0 + 0.5 * @max(0.0, cells.v_m[i] - cfg.v_rest));
        const next_atp = cells.atp[i] + dt * (cells.datp[i] + synth - activity_burn);
        cells.atp[i] = std.math.clamp(next_atp, 0.0, cfg.atp_cap);

        // 6. Secretory output (active in gland cells when Ca2+ crosses release threshold).
        if (cfg.secretion_gain > 0.0 and cells.ca[i] > 0.15 and cells.atp[i] > 0.05) {
            const out = cfg.secretion_gain * (cells.ca[i] - 0.15) * dt;
            cells.secretion[i] = out;
            cells.atp[i] = @max(0.0, cells.atp[i] - out * 0.08);
        } else {
            cells.secretion[i] = 0.0;
        }
    }
}

/// Bioelectric wound healing: dead cells pull spare ATP from intact gap-junction
/// neighbors to rebuild their membrane (`regrow: 0 -> 1`) and revive.
pub fn stepRegeneration(
    cells: *cell.CellBuffers,
    junctions: []const sig.GapJunction,
    dt: f32,
) void {
    const heal_rate: f32 = 0.45; // regrow progress per second per well-fed neighbor
    const atp_cost_per_regrow: f32 = 0.28; // real metabolic cost paid by neighbors

    for (junctions) |j| {
        const a: usize = j.a;
        const b: usize = j.b;
        if (cells.alive[a] == cells.alive[b]) continue;

        const donor: usize = if (cells.alive[a]) a else b;
        const target: usize = if (cells.alive[a]) b else a;

        // Donor only donates spare ATP above a survival margin.
        if (cells.atp[donor] <= 0.25) continue;

        const delta_regrow = @min(1.0 - cells.regrow[target], heal_rate * dt);
        const cost = delta_regrow * atp_cost_per_regrow;
        if (cells.atp[donor] - cost < 0.20) continue;

        cells.atp[donor] -= cost;
        cells.regrow[target] += delta_regrow;
    }

    for (0..cells.count) |i| {
        if (!cells.alive[i] and cells.regrow[i] >= 1.0) {
            cells.alive[i] = true;
            cells.hp[i] = 0.55;
            cells.regrow[i] = 1.0;
            cells.v_m[i] = cells.config[i].v_rest;
            cells.ca[i] = 0.0;
            cells.atp[i] = 0.22;
        }
    }
}

/// Apply localized physical damage to a single cell.
///
/// Dermal armor absorbs `config.armor` of the blow. Even a non-lethal hit
/// injects an immediate nociceptive pain burst (`v_m = +1.0`, `ca = +1.0`)
/// that propagates into downstream reflexes on the very next tick.
pub fn applyDamage(cells: *cell.CellBuffers, idx: usize, raw_damage: f32) f32 {
    if (idx >= cells.count or !cells.alive[idx] or raw_damage <= 0.0) return 0.0;

    const cfg = cells.config[idx];
    const effective = raw_damage * (1.0 - std.math.clamp(cfg.armor, 0.0, 0.85));
    cells.hp[idx] = @max(0.0, cells.hp[idx] - effective);

    // Instant bioelectric pain depolarization!
    cells.v_m[idx] = std.math.clamp(cells.v_m[idx] + cfg.pain_gain * 1.5, -1.0, 1.0);
    cells.ca[idx] = std.math.clamp(cells.ca[idx] + cfg.pain_gain * 1.1, 0.0, 2.0);

    if (cells.hp[idx] <= 0.0) {
        cells.alive[idx] = false;
        cells.hp[idx] = 0.0;
        cells.regrow[idx] = 0.0;
        cells.v_m[idx] = 0.0;
        cells.ca[idx] = 0.0;
    }
    return effective;
}
