# PARK CREW development rules

## Sources of truth

1. Product requirements and balance values: `reference/PARK_CREW_GDD_v1.0_RU.md`.
2. Mandatory manual-gameplay and Gate 1 acceptance contract: `docs/flow-and-choice-principles.md`.
   It records decision `PC-DESIGN-001`; a technically working system that violates this contract is not done.
3. Mandatory fun, juice, social-play, and microdetail contract: `docs/fun-and-juice-principles.md`.
   It records decision `PC-DESIGN-002`; fun and feedback are designed with a player-visible feature, not
   deferred to an unspecified polish pass.
4. Mandatory embodied friendslop action contract: `docs/friendslop-action-principles.md`.
   It records decision `PC-DESIGN-003`; multiplying hotspots, input prompts, panels, or travel does not
   count as gameplay. Core work needs a shared physical object, expressive verbs, useful social friction,
   causal recoverable mistakes, and explicit research-to-mechanic evidence.
5. Engine practices and API guidance: `reference/godot-docs-html-stable/`. Its index currently identifies
   the snapshot as the Godot 4.7 branch, so every version-sensitive API or CLI flag must also be verified
   against the installed Godot 4.6.3 binary.
6. Before implementing a player-visible system, read its relevant GDD section, complete the design cards
   in `docs/flow-and-choice-principles.md` and `docs/fun-and-juice-principles.md`, complete the action-grammar
   trace required by `docs/friendslop-action-principles.md`, and read the matching local Godot pages. Pure
   infrastructure needs the cards only when it creates player-visible behavior.
7. GDD numbers belong in typed `Resource` data, never as unexplained literals in gameplay logic.

## Local tools

- Godot GUI: `D:/Projects/Godot/Godot_v4.6.3-stable_win64.exe/Godot_v4.6.3-stable_win64.exe`
- Godot CLI: `D:/Projects/Godot/Godot_v4.6.3-stable_win64.exe/Godot_v4.6.3-stable_win64_console.exe`
- Blender: `D:/Program Files/Blender Foundation/Blender 5.2/blender.exe`
- Krita: `D:/Program Files/Krita (x64)/bin/krita.exe`
- Audacity: `C:/Program Files/Audacity/Audacity.exe`

Run `tools/verify.ps1` after gameplay or scene changes.
The complete toolchain and MCP contract is documented in `docs/toolchain.md`.

## Architecture

- Use feature-first folders. Keep a scene, its scripts, feature-specific resources, and assets together.
- Use fully typed GDScript. File/folder names are `snake_case`; node/class names are `PascalCase`.
- A `Node` is for SceneTree lifecycle, transforms, processing, UI, or RPC. Use `Resource` for definitions
  and `RefCounted` for lightweight runtime models.
- Do not create a global `GameManager` or a global event bus. Match state is owned by the `Match` tree.
- Reusable scenes do not walk upward with `get_parent()` chains or absolute `/root/Main/...` paths.
  Their owner injects dependencies or connects typed signals.
- Autoloads are reserved for state that must survive scene changes: settings, scene routing, lobby, saves.
- Multiplayer is host-authoritative. Clients submit intent; the host validates money, construction, rides,
  guests, inventory, staff, events, power, and persistent state.
- Keep transport/session code separate from gameplay so ENet can later be replaced by Steam transport.
- Avoid one heavy processing node per guest. Crowd tiers use centralized fixed-rate simulation.
- Ride safety and timing come from an authoritative state machine; physics is visual presentation only.
- Use wrapper/inherited gameplay scenes around imported `.glb`; never edit generated import results.
- Canonical content coordinates are GDD `(X, Y, Z-height)`. Convert once to Godot `(X, Y-up, Z)` via
  `GddCoordinates`; GDD north maps to Godot `-Z`.

## Flow and physical interaction

- An object root owns state but is not a universal interaction button. Put explicit interaction points on
  physical components such as panels, gates, hatches, parts, dispensers, stalls, breakers, and sockets.
- Do not expose `suggested_next_action` or equivalent APIs that choose a meaningful solution for the player.
- Multiple interaction points are not sufficient by themselves. Each core exemplar needs a context with at
  least two viable approaches whose time, resource, risk, quality, throughput, or reliability differs.
- Embed pace and difficulty choices in world actions. Do not interrupt normal play with repeated modal
  difficulty questions or use hidden performance-based DDA as a substitute for player control.
- Every committed action needs immediate world feedback. HUD text alone is not enough.
- Routine work becomes delegable or automatable after it is learned. Timed work runs in the background or
  offers parallel activity; unchosen waiting at a panel is not gameplay.
- Co-op stations use host-owned claims per socket and allow different sockets to progress in parallel.
- FTUE teaches affordances and consequences, then lets the player decide; it does not encode one mandatory
  chain of correct `E` presses.
- Several `E` hotspots, control walls, and walking between panels are still one failed interaction grammar.
  At least one core verb must use aim, direction, timing, rhythm, transport, or maintained physical state.
- Friction is allowed only when it creates a decision, role, handoff, timing problem, readable risk, or
  social contact. Compact shared work or a machine that brings work to the crew is preferred to errands.
- Safe mistakes continue play through a causal, visible consequence and a recovery of at most a few
  seconds; they do not merely display `REJECTED`, reset the procedure, or destroy a costly item.

## Fun, juice, and microdetails

- Every new or changed player-visible feature starts with a Fun/Juice Card. State the intended kind of fun,
  learnable pattern, choice, autonomy/competence/relatedness support, social surface, failure/recovery,
  variation, microdetails, feedback budget, accessibility, and human-test evidence.
- A core action must have local feel, an immediate observable world change, and a consequence that another
  player or the living park can perceive. HUD-only results are not complete.
- Design anticipation, active progress, commit/rejection, recovery, and aftermath together with semantic
  behavior. Do not defer animation, sound, object state, NPC reaction, or co-op visibility to "polish".
- Generate detail from state, traits, needs, environment, witnesses, and cooldowns. Prefer a few composable
  rules over one-off scripted jokes or random ambient noise.
- Funny chaos must remain causal, legible, and recoverable. Broken navigation, uncontrolled root tilt,
  invalid seating, clipping through solid geometry, or unexplained physics are blockers rather than charm.
- Player bodies, tools, carried items, gestures, and interaction progress are readable to teammates. Voice
  is never the only channel; provide spatial/nonverbal alternatives where the GDD requires them.
- Feature-owned typed signals drive feature-owned presentation controllers. Do not create a global fun or
  feedback event bus. Host owns semantic consequences; clients may predict safe cosmetic response.
- Crowd detail remains centralized and tiered. Give reactions, audio, VFX, and rare beats explicit priority,
  concurrency, cooldown, LOD, network, and accessibility budgets; never add heavy processing per guest.
- Preserve deliberate quiet and social breathing room. Eliminate unresponsive input and forced idle waits,
  not every calm second.

## Verification

- Validate scripts/scenes headlessly before visual testing.
- Add deterministic tests for state machines, formulas, guards, serialization, and authority checks.
- For networking, test host and client as separate processes, including latency/reconnect cases.
- Do not change a GDD balance number to make a test pass. Change the data deliberately and document it.
