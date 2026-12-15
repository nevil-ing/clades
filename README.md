# Clades

**Building a living multicellular organism from the ground up in Zig — starting from single-cell bioelectric ion dynamics, gap junctions, and chemical synapses, up to full articulated bodies that sense, steer, flinch, metabolize, and heal.**

`clades` is a standalone, zero-dependency Zig sandbox spun out from [Evolving Societies](https://github.com/nevil-ing/evolving-societies) so individual organism biology can be engineered, profiled, and understood deeply before scaling to ecosystems of thousands of beings.

## Guiding Principles

1. **Bottom-Up Emergence:** Movement, turning, rhythmic gait, pain reflexes, and wound regeneration emerge from cellular ion dynamics and local signaling — not top-down scripted animations or hardcoded reflex `if`-statements.
2. **One Generic Cell, Continuous Differentiation (Data-Oriented SoA):** Every cell shares the same flat parallel buffers (`v_m`, `na`, `k`, `ca`, `atp`, `hp`, `regrow`). What makes a cell a `sensor`, `nerve`, `pacemaker`, `muscle`, `gut`, `skin`, or `gland` is its heritable **genome configuration vector** (`CellConfig`), just like gene expression in real biology.
3. **Pure, Stateless Physics Functions:** Simulation math lives in stateless functions taking explicit slices and a fixed timestep `dt`. Every tick is deterministic, order-independent, and easy to unit-test.
4. **Honest Mechanics:** Left/right thrust creates real physical torque ($\tau = \mathbf{r} \times \mathbf{f}$). Passive gap junctions conserve charge. Healing drains real intracellular ATP. Losing a left sensor blinds the left side until it regrows.

## Repository Map

```text
clades/
├── build.zig               # Zig 0.17 build (library, CLI harness, unit tests)
├── build.zig.zon           # Package manifest (importable later into other Zig projects)
└── src/
    ├── root.zig            # Library entry point re-exporting all modules
    ├── cell.zig            # CellKind, Region, CellConfig (genome vector) & SoA CellBuffers
    ├── signaling.zig       # GapJunction (electrical) & ChemicalSynapse (directed relay)
    ├── bioelectrics.zig    # Pure stateless ion/voltage/ATP/synapse/regeneration update kernels
    ├── locomotion.zig      # Smooth sigmoid voltage-to-thrust, force & torque (r x f) integration
    ├── body.zig            # Blueprint builders for all 5 body archetypes
    ├── clade.zig           # Deterministic organism orchestrator & environment sampling hooks
    ├── main.zig            # CLI demo runner showing live telemetry across biological scenarios
    └── tests.zig           # Verification suite (conservation, synapses, torque, chemotaxis, flinch, healing)
```

## Quick Start (Zig 0.17.0)

```bash
# Run the full biophysical verification test suite
zig build test --summary all

# Run the interactive CLI telemetry scenarios (chemotaxis, pain flinch, injury & regeneration)
zig build run

# Inspect a specific body archetype (zygote, proto_worm, tetrapod, stalker, hauler)
zig build run -- --body stalker --ticks 120
```

## Cell Types & Starter Body Archetypes

- **8 cell differentiation profiles (`src/cell.zig`):** `stem`, `sensor`, `nerve`, `pacemaker`, `muscle`, `gut`, `skin`, and `gland` — all stored in one uniform SoA buffer and differentiated purely via continuous `CellConfig` genome vectors.
- **5 starter body archetypes (`src/body.zig`):** `zygote` (1 cell), `proto_worm` (6 cells), `tetrapod` (18 cells, 4 legs), `stalker` (18 cells, sleek hunter), and `hauler` (22 cells, broad armored 3-pair builder).

## Planned Progression

- **Stage 1 (Current):** Pure Zig SoA bioelectric engine, all 8 cell types, 5 body archetypes, deterministic tests & CLI telemetry harness.
- **Stage 2:** Interactive **Microscope Viewer** (Raylib) — watch a single organism crawl in a Petri arena, drop food scents, poke/injure individual cells, and watch cyan `V_m` / amber `Ca2+` waves race across its body live.
- **Stage 3:** **2D Soft-Body Springs & Embryogenesis** — divide from a 1-cell `zygote` into a multi-region body using morphogen gradients and spring-damper cell physics.
- **Stage 4:** **Evolution & Package Bridge** — evolve body plans and synaptic wiring directly, then import `clades` as a Zig package into `evolving-societies`.
