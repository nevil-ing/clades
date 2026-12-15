//! Pure data definitions and Structure-of-Arrays (SoA) buffers for living cells.
//!
//! Design rule: every cell in an organism shares the exact same state slices.
//! Cell specialization (`sensor`, `nerve`, `pacemaker`, `muscle`, `gut`, `skin`,
//! `gland`, `stem`) is expressed purely through its continuous `CellConfig`
//! genome vector rather than separate class hierarchies.

const std = @import("std");

/// The 8 developmental cell presets.
/// Every preset maps to a continuous `CellConfig` genome vector.
pub const CellKind = enum(u8) {
    stem,
    sensor,
    nerve,
    pacemaker,
    muscle,
    gut,
    skin,
    gland,

    pub fn label(k: CellKind) []const u8 {
        return switch (k) {
            .stem => "stem",
            .sensor => "sensor",
            .nerve => "nerve",
            .pacemaker => "pacemaker",
            .muscle => "muscle",
            .gut => "gut",
            .skin => "skin",
            .gland => "gland",
        };
    }
};

/// Anatomical body region along the anterior-to-posterior axis.
pub const Region = enum(u8) {
    head,
    core,
    tail,
};

/// Continuous gene-expression vector governing a single cell's biophysics.
pub const CellConfig = struct {
    /// Resting membrane potential in normalized units [-1, +1].
    v_rest: f32 = -0.50,
    /// Intrinsic sodium depolarization drive (elevated in pacemakers).
    na_drive: f32 = 0.0,
    /// Voltage-gated Na+ regenerative excitability (Hodgkin-Huxley style upstroke).
    na_vg_gain: f32 = 0.0,
    /// Resting potassium leak pulling V_m back toward v_rest.
    k_leak: f32 = 1.6,
    /// Strength of Ca2+-activated K+ hyperpolarization (E_K = -1.0; drives CPG rhythm).
    ca_k_feedback: f32 = 0.4,
    /// Speed of intracellular Ca2+ influx/clearance (fast in nerves, slow in pacemakers).
    ca_rate: f32 = 1.5,
    /// Sensitivity to external chemical/tactile stimulus.
    stimulus_gain: f32 = 0.0,
    /// Depolarizing pain spike amplitude when struck.
    pain_gain: f32 = 0.4,
    /// Mechanical thrust force per unit of contractile activation.
    thrust_gain: f32 = 0.0,
    /// Rate of converting food/nutrients into intracellular ATP.
    atp_synthesis: f32 = 0.0,
    /// Maximum intracellular ATP storage capacity.
    atp_cap: f32 = 1.2,
    /// Basal metabolic ATP burn per second.
    atp_burn: f32 = 0.015,
    /// Fraction of incoming damage absorbed [0, 0.85].
    armor: f32 = 0.0,
    /// Rate of chemical secretion when intracellular Ca2+ is elevated.
    secretion_gain: f32 = 0.0,

    /// Standard differentiation profile for each of the 8 cell types.
    pub fn preset(kind: CellKind) CellConfig {
        return switch (kind) {
            .stem => .{
                .v_rest = -0.45,
                .k_leak = 1.5,
                .atp_cap = 1.2,
                .atp_burn = 0.010,
            },
            .sensor => .{
                .v_rest = -0.55,
                .na_vg_gain = 1.6,
                .k_leak = 2.4,
                .ca_k_feedback = 0.20,
                .ca_rate = 4.2,
                .stimulus_gain = 4.2,
                .pain_gain = 0.7,
                .atp_burn = 0.016,
            },
            .nerve => .{
                .v_rest = -0.50,
                .na_vg_gain = 2.6,
                .k_leak = 2.4,
                .ca_k_feedback = 0.25,
                .ca_rate = 4.0,
                .pain_gain = 0.6,
                .atp_burn = 0.014,
            },
            .pacemaker => .{
                // Textbook relaxation oscillator (Hopf instability):
                // fast voltage-gated Na+ upstroke (na_vg_gain = 8.0) coupled to slow
                // Ca2+-activated K+ hyperpolarization (ca_rate = 1.05, E_K = -1.0).
                .v_rest = -0.45,
                .na_drive = 1.25,
                .na_vg_gain = 8.0,
                .k_leak = 1.25,
                .ca_k_feedback = 6.20,
                .ca_rate = 1.05,
                .atp_burn = 0.018,
            },
            .muscle => .{
                .v_rest = -0.55,
                .na_vg_gain = 2.4,
                .k_leak = 2.2,
                .ca_k_feedback = 0.30,
                .ca_rate = 2.6,
                .thrust_gain = 26.0,
                .atp_cap = 1.4,
                .atp_burn = 0.022,
                .armor = 0.12,
            },
            .gut => .{
                .v_rest = -0.45,
                .k_leak = 1.4,
                .atp_synthesis = 0.45,
                .atp_cap = 2.0,
                .atp_burn = 0.008,
                .armor = 0.10,
            },
            .skin => .{
                .v_rest = -0.55,
                .k_leak = 2.0,
                .pain_gain = 1.0,
                .atp_burn = 0.010,
                .armor = 0.55,
            },
            .gland => .{
                .v_rest = -0.50,
                .k_leak = 1.9,
                .secretion_gain = 1.8,
                .atp_burn = 0.015,
            },
        };
    }
};

/// Parameters used when adding a new cell into `CellBuffers`.
pub const CellSpec = struct {
    name: []const u8,
    kind: CellKind,
    region: Region,
    local_x: f32,
    local_y: f32,
    thrust_dx: f32 = 1.0,
    thrust_dy: f32 = 0.0,
    config: ?CellConfig = null,
    initial_v: ?f32 = null,
    initial_atp: f32 = 1.0,
};

/// Flat Structure-of-Arrays (SoA) storage for all cells in an organism (or batch).
///
/// Storing each biophysical channel in its own contiguous slice keeps inner
/// update loops cache-friendly, branchless, and ready for SIMD vectorization.
pub const CellBuffers = struct {
    capacity: usize,
    count: usize = 0,

    // Identity & anatomy
    name: [][]const u8,
    kind: []CellKind,
    region: []Region,
    config: []CellConfig,
    local_x: []f32, // body frame: +x = forward
    local_y: []f32, // body frame: +y = left, -y = right
    thrust_dx: []f32, // unit thrust direction in body frame
    thrust_dy: []f32,

    // Hot biophysical state slices
    v_m: []f32, // membrane potential [-1, +1]
    na: []f32, // sodium excitatory drive [0, 2]
    k: []f32, // potassium repolarizing conductance [0, 4]
    ca: []f32, // intracellular calcium second messenger [0, 2]
    atp: []f32, // local metabolic energy [0, atp_cap]
    hp: []f32, // structural integrity [0, 1]
    regrow: []f32, // wound regeneration progress [0, 1]
    secretion: []f32, // chemical output emitted on the last tick
    alive: []bool,

    // Double-buffered scratch deltas (zero heap allocation during ticks)
    dv: []f32,
    datp: []f32,

    pub fn init(gpa: std.mem.Allocator, capacity: usize) !CellBuffers {
        const self = CellBuffers{
            .capacity = capacity,
            .name = try gpa.alloc([]const u8, capacity),
            .kind = try gpa.alloc(CellKind, capacity),
            .region = try gpa.alloc(Region, capacity),
            .config = try gpa.alloc(CellConfig, capacity),
            .local_x = try gpa.alloc(f32, capacity),
            .local_y = try gpa.alloc(f32, capacity),
            .thrust_dx = try gpa.alloc(f32, capacity),
            .thrust_dy = try gpa.alloc(f32, capacity),
            .v_m = try gpa.alloc(f32, capacity),
            .na = try gpa.alloc(f32, capacity),
            .k = try gpa.alloc(f32, capacity),
            .ca = try gpa.alloc(f32, capacity),
            .atp = try gpa.alloc(f32, capacity),
            .hp = try gpa.alloc(f32, capacity),
            .regrow = try gpa.alloc(f32, capacity),
            .secretion = try gpa.alloc(f32, capacity),
            .alive = try gpa.alloc(bool, capacity),
            .dv = try gpa.alloc(f32, capacity),
            .datp = try gpa.alloc(f32, capacity),
        };
        @memset(self.v_m, 0);
        @memset(self.na, 0);
        @memset(self.k, 0);
        @memset(self.ca, 0);
        @memset(self.atp, 0);
        @memset(self.hp, 0);
        @memset(self.regrow, 0);
        @memset(self.secretion, 0);
        @memset(self.alive, false);
        @memset(self.dv, 0);
        @memset(self.datp, 0);
        return self;
    }

    pub fn deinit(self: *CellBuffers, gpa: std.mem.Allocator) void {
        gpa.free(self.name);
        gpa.free(self.kind);
        gpa.free(self.region);
        gpa.free(self.config);
        gpa.free(self.local_x);
        gpa.free(self.local_y);
        gpa.free(self.thrust_dx);
        gpa.free(self.thrust_dy);
        gpa.free(self.v_m);
        gpa.free(self.na);
        gpa.free(self.k);
        gpa.free(self.ca);
        gpa.free(self.atp);
        gpa.free(self.hp);
        gpa.free(self.regrow);
        gpa.free(self.secretion);
        gpa.free(self.alive);
        gpa.free(self.dv);
        gpa.free(self.datp);
    }

    pub fn addCell(self: *CellBuffers, spec: CellSpec) !u16 {
        if (self.count >= self.capacity) return error.CellBufferFull;
        const idx = self.count;
        self.count += 1;

        const cfg = spec.config orelse CellConfig.preset(spec.kind);
        const dir_len = @sqrt(spec.thrust_dx * spec.thrust_dx + spec.thrust_dy * spec.thrust_dy);
        const inv_len: f32 = if (dir_len > 1e-6) 1.0 / dir_len else 0.0;

        self.name[idx] = spec.name;
        self.kind[idx] = spec.kind;
        self.region[idx] = spec.region;
        self.config[idx] = cfg;
        self.local_x[idx] = spec.local_x;
        self.local_y[idx] = spec.local_y;
        self.thrust_dx[idx] = spec.thrust_dx * inv_len;
        self.thrust_dy[idx] = spec.thrust_dy * inv_len;
        self.v_m[idx] = spec.initial_v orelse cfg.v_rest;
        self.na[idx] = cfg.na_drive;
        self.k[idx] = cfg.k_leak;
        self.ca[idx] = 0.0;
        self.atp[idx] = @min(spec.initial_atp, cfg.atp_cap);
        self.hp[idx] = 1.0;
        self.regrow[idx] = 1.0;
        self.secretion[idx] = 0.0;
        self.alive[idx] = true;
        self.dv[idx] = 0.0;
        self.datp[idx] = 0.0;
        return @intCast(idx);
    }

    pub fn clearScratch(self: *CellBuffers) void {
        @memset(self.dv[0..self.count], 0);
        @memset(self.datp[0..self.count], 0);
    }

    pub fn aliveCount(self: *const CellBuffers) usize {
        var n: usize = 0;
        for (self.alive[0..self.count]) |is_alive| {
            if (is_alive) n += 1;
        }
        return n;
    }

    pub fn totalAtp(self: *const CellBuffers) f32 {
        var sum: f32 = 0;
        for (0..self.count) |i| {
            if (self.alive[i]) sum += self.atp[i];
        }
        return sum;
    }

    pub fn totalVoltage(self: *const CellBuffers) f32 {
        var sum: f32 = 0;
        for (0..self.count) |i| {
            if (self.alive[i]) sum += self.v_m[i];
        }
        return sum;
    }
};
