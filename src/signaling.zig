//! Dual cellular signaling topologies:
//!   1. `GapJunction` — fast, bidirectional passive electrical & ATP coupling.
//!   2. `ChemicalSynapse` — directed, Ca2+-gated, delayed excitatory or inhibitory relay.

const std = @import("std");

/// Bidirectional electrical and metabolic bond between two neighboring cells.
pub const GapJunction = struct {
    a: u16,
    b: u16,
    /// Electrical ion conductance (how rapidly V_m equalizes across the bond).
    g_v: f32 = 1.2,
    /// Metabolic ATP conductance (how rapidly gut energy feeds neighbors).
    g_atp: f32 = 0.65,
};

/// Directed chemical relay from `pre` -> `post`.
///
/// Positive `weight` depolarizes the postsynaptic cell (excitatory Na+ influx).
/// Negative `weight` hyperpolarizes the postsynaptic cell (inhibitory K+/Cl-).
pub const ChemicalSynapse = struct {
    pre: u16,
    post: u16,
    weight: f32,
    /// Minimum presynaptic intracellular Ca2+ required to release vesicles.
    threshold: f32 = 0.12,
    /// Speed at which presynaptic Ca2+ fills the synaptic cleft.
    release_rate: f32 = 6.0,
    /// Speed at which cleft neurotransmitter decays/clears.
    clear_rate: f32 = 5.5,
};

/// Contiguous storage for an organism's electrical and chemical wiring.
pub const SignalingNet = struct {
    junctions: []GapJunction,
    junction_count: usize = 0,

    synapses: []ChemicalSynapse,
    /// Parallel flat slice holding current cleft neurotransmitter concentration [0, 2].
    cleft: []f32,
    synapse_count: usize = 0,

    pub fn init(gpa: std.mem.Allocator, max_junctions: usize, max_synapses: usize) !SignalingNet {
        const cleft = try gpa.alloc(f32, max_synapses);
        @memset(cleft, 0);
        return .{
            .junctions = try gpa.alloc(GapJunction, max_junctions),
            .synapses = try gpa.alloc(ChemicalSynapse, max_synapses),
            .cleft = cleft,
        };
    }

    pub fn deinit(self: *SignalingNet, gpa: std.mem.Allocator) void {
        gpa.free(self.junctions);
        gpa.free(self.synapses);
        gpa.free(self.cleft);
    }

    pub fn addJunction(self: *SignalingNet, j: GapJunction) !void {
        if (self.junction_count >= self.junctions.len) return error.JunctionBufferFull;
        self.junctions[self.junction_count] = j;
        self.junction_count += 1;
    }

    pub fn addSynapse(self: *SignalingNet, s: ChemicalSynapse) !void {
        if (self.synapse_count >= self.synapses.len) return error.SynapseBufferFull;
        self.synapses[self.synapse_count] = s;
        self.cleft[self.synapse_count] = 0.0;
        self.synapse_count += 1;
    }

    pub fn activeJunctions(self: *const SignalingNet) []const GapJunction {
        return self.junctions[0..self.junction_count];
    }

    pub fn activeSynapses(self: *const SignalingNet) []const ChemicalSynapse {
        return self.synapses[0..self.synapse_count];
    }

    pub fn activeCleft(self: *SignalingNet) []f32 {
        return self.cleft[0..self.synapse_count];
    }
};
