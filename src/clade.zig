//! Organism orchestrator: ties together SoA `CellBuffers`, `SignalingNet`,
//! pure `bioelectrics` kernels, and `locomotion` force/torque integration on an
//! exact `u64` integer tick clock.

const std = @import("std");
const cell = @import("cell.zig");
const sig = @import("signaling.zig");
const bio = @import("bioelectrics.zig");
const loco = @import("locomotion.zig");
const body = @import("body.zig");

/// A localized odor/chemical plume in 2D space that `sensor` cells sample at
/// their exact physical world coordinates.
pub const ScentSource = struct {
    x: f32,
    y: f32,
    strength: f32 = 1.0,
    /// Characteristic radial falloff length (Gaussian plume).
    radius: f32 = 28.0,

    pub fn sample(self: ScentSource, wx: f32, wy: f32) f32 {
        const dx = wx - self.x;
        const dy = wy - self.y;
        const inv_r2 = 1.0 / @max(self.radius * self.radius, 1.0);
        return self.strength * @exp(-(dx * dx + dy * dy) * inv_r2);
    }
};

pub const Organism = struct {
    archetype: body.Archetype,
    tick: u64 = 0,
    pose: loco.Pose,
    cells: cell.CellBuffers,
    net: sig.SignalingNet,
    landmarks: body.Landmarks,
    stimuli: []f32, // scratch per-cell external stimulus buffer
    last_wrench: loco.Wrench = .{},
    last_secretion: f32 = 0.0,

    pub fn init(gpa: std.mem.Allocator, archetype: body.Archetype) !Organism {
        var built = try body.build(gpa, archetype);
        errdefer {
            built.cells.deinit(gpa);
            built.net.deinit(gpa);
        }
        const stimuli = try gpa.alloc(f32, built.cells.capacity);
        @memset(stimuli, 0);

        return .{
            .archetype = archetype,
            .pose = built.pose,
            .cells = built.cells,
            .net = built.net,
            .landmarks = built.landmarks,
            .stimuli = stimuli,
        };
    }

    pub fn deinit(self: *Organism, gpa: std.mem.Allocator) void {
        gpa.free(self.stimuli);
        self.cells.deinit(gpa);
        self.net.deinit(gpa);
    }

    /// Advance the entire cellular organism by one deterministic fixed tick `dt`.
    pub fn step(self: *Organism, dt: f32, scents: []const ScentSource, food_intake: f32) void {
        const n = self.cells.count;

        // 1. Sample external scent field at each sensor cell's real world position.
        @memset(self.stimuli[0..n], 0);
        for (0..n) |i| {
            if (!self.cells.alive[i]) continue;
            if (self.cells.config[i].stimulus_gain <= 0.0) continue;
            const wp = loco.cellWorldPos(self.pose, self.cells.local_x[i], self.cells.local_y[i]);
            var total_scent: f32 = 0.0;
            for (scents) |src| total_scent += src.sample(wp[0], wp[1]);
            self.stimuli[i] = total_scent;
        }

        // 2. Dual signaling: passive gap junctions + directed chemical synapses.
        self.cells.clearScratch();
        bio.stepGapJunctions(
            self.cells.v_m[0..n],
            self.cells.atp[0..n],
            self.cells.alive[0..n],
            self.net.activeJunctions(),
            self.cells.dv[0..n],
            self.cells.datp[0..n],
        );
        bio.stepChemicalSynapses(
            self.cells.v_m[0..n],
            self.cells.ca[0..n],
            self.cells.alive[0..n],
            self.net.activeSynapses(),
            self.net.activeCleft(),
            self.cells.dv[0..n],
            dt,
        );

        // 3. Ion channels (Na+/K+/Ca2+), V_m, ATP metabolism, and gland secretion.
        bio.stepIonsAndVoltage(&self.cells, self.stimuli[0..n], food_intake, dt);

        // 4. Bioelectric wound regeneration (draws real ATP from living neighbors).
        bio.stepRegeneration(&self.cells, self.net.activeJunctions(), dt);

        // 5. Smooth sigmoid voltage-to-thrust -> net force & torque -> 2D motion.
        self.last_wrench = loco.computeWrench(&self.cells, dt);
        loco.integratePose(&self.pose, self.last_wrench, dt);

        var sec: f32 = 0.0;
        for (self.cells.secretion[0..n]) |v| sec += v;
        self.last_secretion = sec;
        self.tick += 1;
    }

    /// Damage a specific cell index directly (returns effective post-armor HP lost).
    pub fn biteCell(self: *Organism, idx: usize, raw_damage: f32) f32 {
        return bio.applyDamage(&self.cells, idx, raw_damage);
    }

    /// Apply a localized world-space bite to the closest living cell to `(wx, wy)`.
    pub fn biteAtWorldPos(self: *Organism, wx: f32, wy: f32, raw_damage: f32) ?usize {
        var best_idx: ?usize = null;
        var best_d2: f32 = std.math.inf(f32);
        for (0..self.cells.count) |i| {
            if (!self.cells.alive[i]) continue;
            const wp = loco.cellWorldPos(self.pose, self.cells.local_x[i], self.cells.local_y[i]);
            const dx = wp[0] - wx;
            const dy = wp[1] - wy;
            const d2 = dx * dx + dy * dy;
            if (d2 < best_d2) {
                best_d2 = d2;
                best_idx = i;
            }
        }
        if (best_idx) |idx| {
            _ = self.biteCell(idx, raw_damage);
            return idx;
        }
        return null;
    }
};
