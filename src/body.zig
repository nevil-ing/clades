//! Blueprint builders for all 5 starter multicellular body archetypes:
//!   1. `zygote`     (1 cell)   - single undifferentiated stem cell
//!   2. `proto_worm` (6 cells)  - minimal linear chain (sensor -> nerve -> gut -> pacemaker -> muscle -> gland)
//!   3. `tetrapod`   (18 cells) - balanced terrestrial walker (head + core + tail + 2 pairs of legs)
//!   4. `stalker`    (18 cells) - sleek, wide-splayed hunter (high speed & torque, lighter armor)
//!   5. `hauler`     (22 cells) - broad, 3-pair armored builder (high ATP storage & dermal armor)
//!
//! Every archetype is assembled strictly out of generic cells (`CellConfig`),
//! electrical `GapJunction`s, and directed `ChemicalSynapse`s.

const std = @import("std");
const cell = @import("cell.zig");
const sig = @import("signaling.zig");
const loco = @import("locomotion.zig");

pub const Archetype = enum(u8) {
    zygote,
    proto_worm,
    tetrapod,
    stalker,
    hauler,

    pub fn fromName(name: []const u8) ?Archetype {
        return std.meta.stringToEnum(Archetype, name);
    }
};

/// Named indices into `CellBuffers` so tests and tools can inspect or poke
/// specific organs without relying on magic index numbers.
pub const Landmarks = struct {
    sensor_l: ?u16 = null,
    sensor_r: ?u16 = null,
    nerve_l: ?u16 = null,
    nerve_r: ?u16 = null,
    cpg_l: ?u16 = null,
    cpg_r: ?u16 = null,
    gut_main: ?u16 = null,
    skin_l: ?u16 = null,
    skin_r: ?u16 = null,
    muscle_fl: ?u16 = null,
    muscle_fr: ?u16 = null,
    muscle_rl: ?u16 = null,
    muscle_rr: ?u16 = null,
    muscle_tail: ?u16 = null,
    gland_tail: ?u16 = null,
};

pub const BuiltBody = struct {
    cells: cell.CellBuffers,
    net: sig.SignalingNet,
    pose: loco.Pose,
    landmarks: Landmarks,
};

pub fn build(gpa: std.mem.Allocator, archetype: Archetype) !BuiltBody {
    return switch (archetype) {
        .zygote => buildZygote(gpa),
        .proto_worm => buildProtoWorm(gpa),
        .tetrapod => buildBilaterian(gpa, .{
            .core_half_width = 4.2,
            .sensor_x = 11.5,
            .sensor_y = 4.8,
            .limb_pairs = 2,
            .muscle_gain = 26.0,
            .tail_gain = 18.0,
            .armor = 0.55,
            .mass = 1.0,
            .inertia = 14.0,
        }),
        .stalker => buildBilaterian(gpa, .{
            .core_half_width = 3.2,
            .sensor_x = 13.5,
            .sensor_y = 6.2,
            .limb_pairs = 2,
            .muscle_gain = 33.0,
            .tail_gain = 28.0,
            .armor = 0.30,
            .mass = 0.82,
            .inertia = 11.0,
        }),
        .hauler => buildBilaterian(gpa, .{
            .core_half_width = 5.4,
            .sensor_x = 10.5,
            .sensor_y = 4.4,
            .limb_pairs = 3,
            .muscle_gain = 23.0,
            .tail_gain = 12.0,
            .armor = 0.68,
            .mass = 1.38,
            .inertia = 22.0,
        }),
    };
}

fn buildZygote(gpa: std.mem.Allocator) !BuiltBody {
    var cells = try cell.CellBuffers.init(gpa, 4);
    errdefer cells.deinit(gpa);
    var net = try sig.SignalingNet.init(gpa, 4, 4);
    errdefer net.deinit(gpa);

    _ = try cells.addCell(.{
        .name = "zygote",
        .kind = .stem,
        .region = .core,
        .local_x = 0,
        .local_y = 0,
    });

    return .{
        .cells = cells,
        .net = net,
        .pose = .{ .mass = 0.4, .inertia = 4.0 },
        .landmarks = .{},
    };
}

fn buildProtoWorm(gpa: std.mem.Allocator) !BuiltBody {
    var cells = try cell.CellBuffers.init(gpa, 8);
    errdefer cells.deinit(gpa);
    var net = try sig.SignalingNet.init(gpa, 12, 8);
    errdefer net.deinit(gpa);

    const sens = try cells.addCell(.{ .name = "sensor_head", .kind = .sensor, .region = .head, .local_x = 7.5, .local_y = 0 });
    const nrv = try cells.addCell(.{ .name = "nerve_head", .kind = .nerve, .region = .head, .local_x = 4.0, .local_y = 0 });
    const gut = try cells.addCell(.{ .name = "gut_core", .kind = .gut, .region = .core, .local_x = 1.0, .local_y = 0, .initial_atp = 1.6 });
    const cpg = try cells.addCell(.{ .name = "pacemaker", .kind = .pacemaker, .region = .core, .local_x = -2.0, .local_y = 0, .initial_v = 0.15 });
    const mus = try cells.addCell(.{ .name = "muscle_tail", .kind = .muscle, .region = .tail, .local_x = -5.0, .local_y = 0 });
    const gld = try cells.addCell(.{ .name = "gland_tail", .kind = .gland, .region = .tail, .local_x = -8.0, .local_y = 0 });

    // Linear gap-junction backbone for ATP & passive ion coupling.
    const chain = [_][2]u16{ .{ sens, nrv }, .{ nrv, gut }, .{ gut, cpg }, .{ cpg, mus }, .{ mus, gld } };
    for (chain) |pair| try net.addJunction(.{ .a = pair[0], .b = pair[1], .g_v = 1.1, .g_atp = 0.85 });

    // Forward chemical relays: sensor & pacemaker drive the tail muscle and gland.
    try net.addSynapse(.{ .pre = sens, .post = nrv, .weight = 2.8 });
    try net.addSynapse(.{ .pre = nrv, .post = mus, .weight = 2.6 });
    try net.addSynapse(.{ .pre = cpg, .post = mus, .weight = 1.8 });
    try net.addSynapse(.{ .pre = mus, .post = gld, .weight = 1.6 });

    return .{
        .cells = cells,
        .net = net,
        .pose = .{ .mass = 0.65, .inertia = 8.0 },
        .landmarks = .{
            .sensor_l = sens,
            .nerve_l = nrv,
            .cpg_l = cpg,
            .gut_main = gut,
            .muscle_tail = mus,
            .gland_tail = gld,
        },
    };
}

const BilaterianParams = struct {
    core_half_width: f32,
    sensor_x: f32,
    sensor_y: f32,
    limb_pairs: u8, // 2 (tetrapod/stalker) or 3 (hauler)
    muscle_gain: f32,
    tail_gain: f32,
    armor: f32,
    mass: f32,
    inertia: f32,
};

fn buildBilaterian(gpa: std.mem.Allocator, p: BilaterianParams) !BuiltBody {
    const cap: usize = if (p.limb_pairs >= 3) 24 else 20;
    var cells = try cell.CellBuffers.init(gpa, cap);
    errdefer cells.deinit(gpa);
    var net = try sig.SignalingNet.init(gpa, 48, 40);
    errdefer net.deinit(gpa);

    var skin_cfg = cell.CellConfig.preset(.skin);
    skin_cfg.armor = p.armor;

    var leg_cfg = cell.CellConfig.preset(.muscle);
    leg_cfg.thrust_gain = p.muscle_gain;

    var tail_cfg = cell.CellConfig.preset(.muscle);
    tail_cfg.thrust_gain = p.tail_gain;

    // ------------------------------------------------------------------
    // 1. HEAD REGION (6 cells): sensors, jaw/mouth gut, ganglia, brow skin
    // ------------------------------------------------------------------
    const sensor_l = try cells.addCell(.{ .name = "sensor_L", .kind = .sensor, .region = .head, .local_x = p.sensor_x, .local_y = p.sensor_y });
    const sensor_r = try cells.addCell(.{ .name = "sensor_R", .kind = .sensor, .region = .head, .local_x = p.sensor_x, .local_y = -p.sensor_y });
    const skin_head = try cells.addCell(.{ .name = "skin_head", .kind = .skin, .region = .head, .local_x = 8.0, .local_y = 0, .config = skin_cfg });
    const gut_mouth = try cells.addCell(.{ .name = "gut_mouth", .kind = .gut, .region = .head, .local_x = 6.2, .local_y = 0, .initial_atp = 1.5 });
    const nerve_l = try cells.addCell(.{ .name = "nerve_L", .kind = .nerve, .region = .head, .local_x = 5.0, .local_y = 2.2 });
    const nerve_r = try cells.addCell(.{ .name = "nerve_R", .kind = .nerve, .region = .head, .local_x = 5.0, .local_y = -2.2 });

    // ------------------------------------------------------------------
    // 2. CORE REGION: CPG pacemakers, central gut, flank skin & paired limbs
    // ------------------------------------------------------------------
    const cpg_l = try cells.addCell(.{ .name = "cpg_L", .kind = .pacemaker, .region = .core, .local_x = 1.5, .local_y = 1.4, .initial_v = 0.45 });
    cells.ca[cpg_l] = 0.20;
    const cpg_r = try cells.addCell(.{ .name = "cpg_R", .kind = .pacemaker, .region = .core, .local_x = 1.5, .local_y = -1.4, .initial_v = -0.55 });
    const gut_core = try cells.addCell(.{ .name = "gut_core", .kind = .gut, .region = .core, .local_x = 0.0, .local_y = 0.0, .initial_atp = 1.8 });
    const nerve_spine = try cells.addCell(.{ .name = "nerve_spine", .kind = .nerve, .region = .core, .local_x = -3.2, .local_y = 0.0 });
    const skin_l = try cells.addCell(.{ .name = "skin_L", .kind = .skin, .region = .core, .local_x = 0.0, .local_y = p.core_half_width, .config = skin_cfg });
    const skin_r = try cells.addCell(.{ .name = "skin_R", .kind = .skin, .region = .core, .local_x = 0.0, .local_y = -p.core_half_width, .config = skin_cfg });

    // Paired walking limb muscles: +y = Left leg, -y = Right leg.
    const leg_y = p.core_half_width + 1.4;
    const muscle_fl = try cells.addCell(.{ .name = "muscle_FL", .kind = .muscle, .region = .core, .local_x = 2.8, .local_y = leg_y, .config = leg_cfg });
    const muscle_fr = try cells.addCell(.{ .name = "muscle_FR", .kind = .muscle, .region = .core, .local_x = 2.8, .local_y = -leg_y, .config = leg_cfg });
    const muscle_rl = try cells.addCell(.{ .name = "muscle_RL", .kind = .muscle, .region = .core, .local_x = -3.0, .local_y = leg_y, .config = leg_cfg });
    const muscle_rr = try cells.addCell(.{ .name = "muscle_RR", .kind = .muscle, .region = .core, .local_x = -3.0, .local_y = -leg_y, .config = leg_cfg });

    var muscle_ml: ?u16 = null;
    var muscle_mr: ?u16 = null;
    var gut_extra: ?u16 = null;
    var skin_rear: ?u16 = null;
    if (p.limb_pairs >= 3) {
        muscle_ml = try cells.addCell(.{ .name = "muscle_ML", .kind = .muscle, .region = .core, .local_x = -0.2, .local_y = leg_y + 0.5, .config = leg_cfg });
        muscle_mr = try cells.addCell(.{ .name = "muscle_MR", .kind = .muscle, .region = .core, .local_x = -0.2, .local_y = -(leg_y + 0.5), .config = leg_cfg });
        gut_extra = try cells.addCell(.{ .name = "gut_store", .kind = .gut, .region = .core, .local_x = -1.8, .local_y = 0.0, .initial_atp = 1.9 });
        skin_rear = try cells.addCell(.{ .name = "skin_rear", .kind = .skin, .region = .core, .local_x = -5.2, .local_y = 0.0, .config = skin_cfg });
    }

    // ------------------------------------------------------------------
    // 3. TAIL REGION (2 cells): propulsion/balance muscle + secretory gland
    // ------------------------------------------------------------------
    const muscle_tail = try cells.addCell(.{ .name = "muscle_tail", .kind = .muscle, .region = .tail, .local_x = -7.2, .local_y = 0.0, .config = tail_cfg });
    const gland_tail = try cells.addCell(.{ .name = "gland_tail", .kind = .gland, .region = .tail, .local_x = -10.2, .local_y = 0.0 });

    // ------------------------------------------------------------------
    // 4. ELECTRICAL & METABOLIC GAP JUNCTIONS (anatomical tissue mesh)
    //    Low g_v between L/R halves preserves stereo lateralization while
    //    g_atp lets gut cells nourish every organ and drive regeneration.
    // ------------------------------------------------------------------
    const junctions = [_]sig.GapJunction{
        // Head tissue
        .{ .a = sensor_l, .b = nerve_l, .g_v = 0.55, .g_atp = 0.75 },
        .{ .a = sensor_r, .b = nerve_r, .g_v = 0.55, .g_atp = 0.75 },
        .{ .a = skin_head, .b = gut_mouth, .g_v = 0.35, .g_atp = 0.70 },
        .{ .a = gut_mouth, .b = nerve_l, .g_v = 0.25, .g_atp = 0.85 },
        .{ .a = gut_mouth, .b = nerve_r, .g_v = 0.25, .g_atp = 0.85 },
        // Head-to-core spine
        .{ .a = gut_mouth, .b = gut_core, .g_v = 0.25, .g_atp = 1.10 },
        .{ .a = nerve_l, .b = cpg_l, .g_v = 0.30, .g_atp = 0.70 },
        .{ .a = nerve_r, .b = cpg_r, .g_v = 0.30, .g_atp = 0.70 },
        // Core ATP & structural mesh
        .{ .a = gut_core, .b = cpg_l, .g_v = 0.20, .g_atp = 0.90 },
        .{ .a = gut_core, .b = cpg_r, .g_v = 0.20, .g_atp = 0.90 },
        .{ .a = gut_core, .b = skin_l, .g_v = 0.20, .g_atp = 0.85 },
        .{ .a = gut_core, .b = skin_r, .g_v = 0.20, .g_atp = 0.85 },
        .{ .a = gut_core, .b = muscle_fl, .g_v = 0.15, .g_atp = 0.95 },
        .{ .a = gut_core, .b = muscle_fr, .g_v = 0.15, .g_atp = 0.95 },
        .{ .a = gut_core, .b = muscle_rl, .g_v = 0.15, .g_atp = 0.95 },
        .{ .a = gut_core, .b = muscle_rr, .g_v = 0.15, .g_atp = 0.95 },
        .{ .a = gut_core, .b = nerve_spine, .g_v = 0.25, .g_atp = 0.95 },
        .{ .a = skin_l, .b = muscle_fl, .g_v = 0.25, .g_atp = 0.55 },
        .{ .a = skin_l, .b = muscle_rl, .g_v = 0.25, .g_atp = 0.55 },
        .{ .a = skin_r, .b = muscle_fr, .g_v = 0.25, .g_atp = 0.55 },
        .{ .a = skin_r, .b = muscle_rr, .g_v = 0.25, .g_atp = 0.55 },
        // Tail tissue
        .{ .a = nerve_spine, .b = muscle_tail, .g_v = 0.45, .g_atp = 0.90 },
        .{ .a = muscle_tail, .b = gland_tail, .g_v = 0.50, .g_atp = 0.85 },
    };
    for (junctions) |j| try net.addJunction(j);

    if (muscle_ml) |ml| {
        const mr = muscle_mr.?;
        const ge = gut_extra.?;
        const sr = skin_rear.?;
        try net.addJunction(.{ .a = gut_core, .b = ge, .g_v = 0.25, .g_atp = 1.10 });
        try net.addJunction(.{ .a = ge, .b = ml, .g_v = 0.15, .g_atp = 0.95 });
        try net.addJunction(.{ .a = ge, .b = mr, .g_v = 0.15, .g_atp = 0.95 });
        try net.addJunction(.{ .a = skin_l, .b = ml, .g_v = 0.25, .g_atp = 0.55 });
        try net.addJunction(.{ .a = skin_r, .b = mr, .g_v = 0.25, .g_atp = 0.55 });
        try net.addJunction(.{ .a = nerve_spine, .b = sr, .g_v = 0.30, .g_atp = 0.70 });
    }

    // ------------------------------------------------------------------
    // 5. DIRECTED CHEMICAL SYNAPSES (emergent gait, chemotaxis & reflexes!)
    // ------------------------------------------------------------------
    // A) Half-center CPG oscillator: mutual inhibition drives alternating L/R gait.
    try net.addSynapse(.{ .pre = cpg_l, .post = cpg_r, .weight = -6.5, .release_rate = 10.0, .clear_rate = 7.0 });
    try net.addSynapse(.{ .pre = cpg_r, .post = cpg_l, .weight = -6.5, .release_rate = 10.0, .clear_rate = 7.0 });
    // Diagonal tetrapod trot: cpg_L drives FL + RR; cpg_R drives FR + RL.
    try net.addSynapse(.{ .pre = cpg_l, .post = muscle_fl, .weight = 1.4 });
    try net.addSynapse(.{ .pre = cpg_l, .post = muscle_rr, .weight = 1.4 });
    try net.addSynapse(.{ .pre = cpg_r, .post = muscle_fr, .weight = 1.4 });
    try net.addSynapse(.{ .pre = cpg_r, .post = muscle_rl, .weight = 1.4 });
    try net.addSynapse(.{ .pre = cpg_l, .post = nerve_spine, .weight = 1.2 });
    try net.addSynapse(.{ .pre = cpg_r, .post = nerve_spine, .weight = 1.2 });
    try net.addSynapse(.{ .pre = nerve_spine, .post = muscle_tail, .weight = 1.5 });
    try net.addSynapse(.{ .pre = muscle_tail, .post = gland_tail, .weight = 1.4 });

    // B) Crossed Braitenberg Chemotaxis:
    //    Scent on LEFT (+y) -> sensor_L -> nerve_L -> excites RIGHT legs (-y)
    //    -> right legs push harder -> positive torque -> turns LEFT toward scent!
    try net.addSynapse(.{ .pre = sensor_l, .post = nerve_l, .weight = 3.8, .release_rate = 9.0 });
    try net.addSynapse(.{ .pre = sensor_r, .post = nerve_r, .weight = 3.8, .release_rate = 9.0 });
    try net.addSynapse(.{ .pre = nerve_l, .post = muscle_fr, .weight = 4.4, .release_rate = 9.0 });
    try net.addSynapse(.{ .pre = nerve_l, .post = muscle_rr, .weight = 4.0, .release_rate = 9.0 });
    try net.addSynapse(.{ .pre = nerve_r, .post = muscle_fl, .weight = 4.4, .release_rate = 9.0 });
    try net.addSynapse(.{ .pre = nerve_r, .post = muscle_rl, .weight = 4.0, .release_rate = 9.0 });

    // C) Ipsilateral Pain Flinch Reflex (directed avoidance):
    //    Bite on LEFT flank skin_L (+y) -> excites LEFT legs (+y) & inhibits RIGHT legs (-y)
    //    -> left legs push hard -> negative torque -> whips RIGHT away from attacker!
    try net.addSynapse(.{ .pre = skin_l, .post = muscle_fl, .weight = 4.6, .threshold = 0.15 });
    try net.addSynapse(.{ .pre = skin_l, .post = muscle_rl, .weight = 4.2, .threshold = 0.15 });
    try net.addSynapse(.{ .pre = skin_l, .post = muscle_fr, .weight = -3.8, .threshold = 0.15 });
    try net.addSynapse(.{ .pre = skin_l, .post = muscle_rr, .weight = -3.4, .threshold = 0.15 });

    try net.addSynapse(.{ .pre = skin_r, .post = muscle_fr, .weight = 4.6, .threshold = 0.15 });
    try net.addSynapse(.{ .pre = skin_r, .post = muscle_rr, .weight = 4.2, .threshold = 0.15 });
    try net.addSynapse(.{ .pre = skin_r, .post = muscle_fl, .weight = -3.8, .threshold = 0.15 });
    try net.addSynapse(.{ .pre = skin_r, .post = muscle_rl, .weight = -3.4, .threshold = 0.15 });

    // Alarm secretion burst down the spine when bitten.
    try net.addSynapse(.{ .pre = skin_l, .post = gland_tail, .weight = 3.5, .threshold = 0.2 });
    try net.addSynapse(.{ .pre = skin_r, .post = gland_tail, .weight = 3.5, .threshold = 0.2 });

    if (muscle_ml) |ml| {
        const mr = muscle_mr.?;
        try net.addSynapse(.{ .pre = cpg_r, .post = ml, .weight = 1.2 });
        try net.addSynapse(.{ .pre = cpg_l, .post = mr, .weight = 1.2 });
        try net.addSynapse(.{ .pre = nerve_r, .post = ml, .weight = 2.8 });
        try net.addSynapse(.{ .pre = nerve_l, .post = mr, .weight = 2.8 });
        try net.addSynapse(.{ .pre = skin_l, .post = ml, .weight = 3.6, .threshold = 0.15 });
        try net.addSynapse(.{ .pre = skin_r, .post = mr, .weight = 3.6, .threshold = 0.15 });
    }

    return .{
        .cells = cells,
        .net = net,
        .pose = .{ .mass = p.mass, .inertia = p.inertia },
        .landmarks = .{
            .sensor_l = sensor_l,
            .sensor_r = sensor_r,
            .nerve_l = nerve_l,
            .nerve_r = nerve_r,
            .cpg_l = cpg_l,
            .cpg_r = cpg_r,
            .gut_main = gut_core,
            .skin_l = skin_l,
            .skin_r = skin_r,
            .muscle_fl = muscle_fl,
            .muscle_fr = muscle_fr,
            .muscle_rl = muscle_rl,
            .muscle_rr = muscle_rr,
            .muscle_tail = muscle_tail,
            .gland_tail = gland_tail,
        },
    };
}
