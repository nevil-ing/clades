//! Clades — bottom-up bioelectric multicellular organism simulation in Zig.
//!
//! Public module map:
//!   cell         -> CellKind, Region, CellConfig (genome vector) & SoA CellBuffers
//!   signaling    -> GapJunction (electrical) & ChemicalSynapse (directed relay)
//!   bioelectrics -> Pure stateless ion, voltage, synapse, ATP & regeneration kernels
//!   locomotion   -> Smooth sigmoid voltage-to-thrust, force & torque (r x f) solver
//!   body         -> Blueprint builders for all 5 starter body archetypes
//!   clade        -> Organism orchestrator & deterministic fixed-step tick loop

pub const cell = @import("cell.zig");
pub const signaling = @import("signaling.zig");
pub const bioelectrics = @import("bioelectrics.zig");
pub const locomotion = @import("locomotion.zig");
pub const body = @import("body.zig");
pub const clade = @import("clade.zig");
