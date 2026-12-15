//! Smooth voltage-to-thrust conversion and 2D body force/torque integration.
//!
//! Right-handed 2D body frame:
//!   +x = forward (heading = 0)
//!   +y = left side of the body
//!   -y = right side of the body
//!   torque = r_x * f_y - r_y * f_x
//!     -> Right-side muscle (r_y < 0) pushing forward (f_x > 0) produces POSITIVE torque (turns LEFT).
//!     -> Left-side muscle  (r_y > 0) pushing forward (f_x > 0) produces NEGATIVE torque (turns RIGHT).

const std = @import("std");
const cell = @import("cell.zig");
const bio = @import("bioelectrics.zig");

/// 2D world position, heading, velocity, and inertial parameters of an organism.
pub const Pose = struct {
    x: f32 = 0.0,
    y: f32 = 0.0,
    vx: f32 = 0.0,
    vy: f32 = 0.0,
    heading: f32 = 0.0, // radians; 0 points along +x, +pi/2 along +y
    ang_vel: f32 = 0.0, // rad/s; > 0 turns left (CCW), < 0 turns right (CW)

    mass: f32 = 1.0,
    inertia: f32 = 14.0,
    linear_drag: f32 = 3.2,
    angular_drag: f32 = 4.5,
};

/// Net mechanical output accumulated across all contractile cells on one tick.
pub const Wrench = struct {
    fx_body: f32 = 0.0, // forward (+x) / backward (-x) body-frame thrust
    fy_body: f32 = 0.0, // lateral (+y left / -y right) body-frame thrust
    torque: f32 = 0.0, // angular torque (> 0 turns left, < 0 turns right)
    atp_spent: f32 = 0.0, // total mechanical ATP consumed by active muscles
    active_muscles: u16 = 0,
};

/// Transform a cell's body-local offset `(local_x, local_y)` into world space.
pub fn cellWorldPos(pose: Pose, local_x: f32, local_y: f32) [2]f32 {
    const c = @cos(pose.heading);
    const s = @sin(pose.heading);
    return .{
        pose.x + local_x * c - local_y * s,
        pose.y + local_x * s + local_y * c,
    };
}

/// Convert cellular membrane voltages & intracellular Ca2+ into body force and torque.
///
/// Each contractile cell (`thrust_gain > 0`) maps V_m through a smooth sigmoid
/// into [0, 1], scales by Ca2+ availability, HP, and local ATP, then contributes:
///   F += f_i
///   tau += r_i x f_i = local_x * f_y - local_y * f_x
pub fn computeWrench(cells: *cell.CellBuffers, dt: f32) Wrench {
    var w: Wrench = .{};
    const n = cells.count;

    for (0..n) |i| {
        if (!cells.alive[i]) continue;
        const cfg = cells.config[i];
        if (cfg.thrust_gain <= 0.0) continue;
        if (cells.atp[i] <= 0.02) continue;

        // Smooth sigmoid turns depolarization into graded contraction (never abrupt 0/1).
        const act_v = bio.voltageSigmoid(cells.v_m[i]);
        const ca_mod = std.math.clamp(0.35 + 0.65 * cells.ca[i], 0.0, 1.5);
        const atp_mod = std.math.clamp(cells.atp[i] * 2.5, 0.0, 1.0);
        const activation = act_v * ca_mod * cells.hp[i] * atp_mod;

        const force_mag = activation * cfg.thrust_gain;
        if (force_mag <= 1e-5) continue;

        const fx = force_mag * cells.thrust_dx[i];
        const fy = force_mag * cells.thrust_dy[i];

        w.fx_body += fx;
        w.fy_body += fy;
        // 2D cross product r x f produces physically honest steering torque.
        w.torque += cells.local_x[i] * fy - cells.local_y[i] * fx;
        if (activation > 0.12) w.active_muscles += 1;

        // Mechanical contraction burns local intracellular ATP proportionally.
        const work_atp = activation * 0.055 * dt;
        const spent = @min(cells.atp[i], work_atp);
        cells.atp[i] -= spent;
        w.atp_spent += spent;
    }

    return w;
}

/// Integrate body position and heading forward by `dt` under a computed `Wrench`.
pub fn integratePose(pose: *Pose, wrench: Wrench, dt: f32) void {
    const c = @cos(pose.heading);
    const s = @sin(pose.heading);

    // Rotate body-frame thrust into world coordinates.
    const fx_world = wrench.fx_body * c - wrench.fy_body * s;
    const fy_world = wrench.fx_body * s + wrench.fy_body * c;

    const inv_mass = 1.0 / @max(pose.mass, 0.1);
    const inv_inertia = 1.0 / @max(pose.inertia, 0.5);

    const ax = fx_world * inv_mass - pose.linear_drag * pose.vx;
    const ay = fy_world * inv_mass - pose.linear_drag * pose.vy;
    const alpha = wrench.torque * inv_inertia - pose.angular_drag * pose.ang_vel;

    pose.vx += ax * dt;
    pose.vy += ay * dt;
    pose.ang_vel += alpha * dt;

    pose.x += pose.vx * dt;
    pose.y += pose.vy * dt;
    pose.heading = wrapAngle(pose.heading + pose.ang_vel * dt);
}

/// Keep heading in [-pi, +pi].
pub fn wrapAngle(a: f32) f32 {
    return @mod(a + std.math.pi, std.math.tau) - std.math.pi;
}
