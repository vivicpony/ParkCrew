# PARK CREW

PARK CREW is planned as a first-person cooperative park tycoon for 1–4 players, built with Godot 4.6.3
and Blender. The repository currently targets the much smaller two-player Gate 1 vertical slice from the
GDD; it is not an implementation of the complete release scope.

The complete design baseline is in [`reference/PARK_CREW_GDD_v1.0_RU.md`](reference/PARK_CREW_GDD_v1.0_RU.md).
The current implementation target is Gate 1: the 120 × 90 m vertical slice.
Manual interaction and player-visible features must also pass the project contracts in
[`docs/flow-and-choice-principles.md`](docs/flow-and-choice-principles.md) and
[`docs/fun-and-juice-principles.md`](docs/fun-and-juice-principles.md), plus the embodied friendslop
action contract in
[`docs/friendslop-action-principles.md`](docs/friendslop-action-principles.md). They make meaningful
choice, social-first play, expressive physical verbs, immediate world feedback, and state-driven
microdetails part of implementation rather than an unspecified final polish pass.

## Run

```powershell
& 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64.exe' --path .
```

## Verify

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\verify.ps1
```

The current interaction redesign is being compared outside the production park:

```powershell
.\tools\run_interaction_lab.ps1
```

Keys `1`/`2`/`3` select Running Balance, Suspended Motor, and Living Belt. This R&D scene does not replace
the main scene and its automated tests are not human fun evidence. The exact comparison and reject protocol
is in [`docs/design/interaction_lab_v1.md`](docs/design/interaction_lab_v1.md).

Controls: `WASD`, mouse, `Space`, `Shift`, `E` for primary interaction, `F` for alternate interaction,
and `LMB`/`RMB` for the primary/alternate tool action. `E` also enters/leaves the utility cart.
`C` toggles the ride comfort camera. `B` opens build mode, `Tab` cycles a blueprint, `R` rotates it,
and `LMB` places it while that mode is active. `T` claims the next shared objective. During the end-of-day
report, `I` cycles the available reinvestments, `U` buys the selected one, and `N` starts the next day.
`F5`/`F9` use the development quick save/load slot, `F8` advances the day phase in a debug build,
and `Escape` releases/captures the mouse.

Development networking:

```powershell
# Host
& 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64.exe' --path . -- --server

# Client
& 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64.exe' --path . -- --client=127.0.0.1
```

See [`docs/toolchain.md`](docs/toolchain.md) for the exact local tools and MCP configuration, and
[`docs/save-format.md`](docs/save-format.md) for the current persistence contract and its limits.

The current working tree is a Gate 1 technical candidate: it passes the Godot 4.6.3 headless suite, the
standard ENet convergence/reconnect checks, and a visible 1920 × 1080 Compatibility Medium benchmark on
the development laptop. Those runs are bounded regression evidence, not proof of the minimum-spec,
statistical technical thresholds, packet-loss behavior, or human outcomes in GDD §40.5.
The human criteria and kill criteria in
[`docs/playtest-protocol.md`](docs/playtest-protocol.md) must be evaluated across two meaningful playtest
iterations before Gate 2 production is considered.
