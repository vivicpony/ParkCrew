# Technical architecture

This document records the implementation contract derived from GDD sections 36–38 and the local Godot
best-practices documentation.

## Composition root

```text
Main
├── Match
│   ├── WorldRoot
│   ├── ReplicatedActors
│   ├── ReplicatedProps
│   └── MatchSystems
├── LocalControllers
├── Network
└── UI
```

`Main` wires dependencies. A feature scene owns only children whose lifecycle belongs to that feature.
Local input controllers are kept separate from replicated actors so multiplayer does not duplicate input.

## Runtime layers

1. **Definitions** — immutable typed Resources containing GDD values.
2. **Domain state** — deterministic state machines and lightweight runtime models.
3. **Match systems** — fixed-rate host-authoritative simulation and registries.
4. **Presentation** — scenes, animation, audio, effects, and local UI.
5. **Session** — ENet/Steam transport adapter, commands, snapshots, permissions, and replication.
6. **Persistence** — versioned semantic snapshots and sequential migrations.

Dependencies point downward. Presentation observes semantic state and must not decide money, safety, or
ride timing.

## Spatial interaction and procedure boundary

Decisions `PC-DESIGN-001` and `PC-DESIGN-003`, recorded in
`docs/flow-and-choice-principles.md` and `docs/friendslop-action-principles.md`, reject both the Gate 1
prototype's universal context action and its later replacement with walls of repeated hotspots. A feature
root remains the owner of authoritative semantic state, but it must not act as the single interaction target
for unrelated subsystems.

Reusable physical interaction points carry explicit `point_id`, `component_id`, and supported `action_id`
data. Examples include an operator panel, entry gate, service disconnect, hatch latch, belt socket, drink
tap, rear crate socket, toilet stall, breaker, or workshop bench. They submit intent to an injected
feature-owned controller and never mutate authoritative state directly.

Action and procedure definitions are typed Resources. At minimum they define prerequisites, required tool
or item, duration/cancel behavior, target component, semantic effect, immediate presentation cue, and any
alternative branch. Feature state machines continue to own safety and lifecycle outcomes; procedure state
records completed component steps rather than advancing a generic "next action".

The host validates the exact interaction point, distance, state revision, prerequisites, tool/item,
available inventory, and point claim. A claim is exclusive per point, expires or releases on disconnect,
and does not block work at other points. Discrete commits use reliable idempotent commands; held/series
progress is host-owned and only spends an item on successful commit. Persistence stores procedure branch,
component state, open covers/latches, temporary repairs, progress, and claims only where ownership must
survive a reconnect.

Presentation mirrors semantic state immediately: a component moves, changes material/light, accepts or
releases an item, emits a distinct sound, or changes an observable process. A text prompt is supplementary
feedback, not the sole result of an action.

The number and spacing of interaction points are not architecture-level evidence of gameplay depth.
Player-visible core work must include at least one embodied action based on direction, timing, rhythm,
transport, aim, or maintained physical state. Several inputs may address different motions of one real
component—for example forward/reverse jog or opposite ratchet strokes—while inverse state operations such
as open/close may resolve contextually on that component. Such contextual resolution may not select a
meaningful repair strategy for the player.

Useful multiplayer friction operates on shared world state. A teammate's action changes the geometry,
timing, available move, risk, or recovery seen by another player; merely shortening a progress timer does
not satisfy the contract. Host snapshots therefore replicate semantic detents, locks, strokes, stages, and
committed consequences, while bounce, vibration, sound variation, and other safe response remain transient
presentation.

## Feedback, fun, and microdetail boundary

Decision `PC-DESIGN-002` and `docs/fun-and-juice-principles.md` make feedback and social readability part of
feature architecture. The semantic layer remains the source of truth; the presentation layer makes that
truth responsive, expressive, and visible to witnesses without becoming a second gameplay authority.

A player-visible feature exposes typed, feature-local lifecycle signals such as action started/progressed,
committed/rejected, state changed, and recovery completed. A feature-owned presentation controller observes
those signals and selects animation, audio, VFX, material/light changes, object motion, and nearby reactions.
Do not route these through a global feedback/event singleton.

Reusable feedback definitions are typed Resources. They describe anticipation, active loop, commit,
rejection, recovery, aftermath, variant pool, priority, cooldown, audience radius, LOD, concurrency limits,
and accessibility alternatives. They may reference presentation assets but never encode authoritative money,
inventory, safety, fault, guest-outcome, or persistence mutations.

The host commits semantic consequences and distributes semantic event ID, actor/component ID, revision, and
a deterministic seed where shared variation matters. A client may immediately predict safe local feel such
as tool wind-up, highlight, hand pose, wheel response, or UI acknowledgement; rejection must cancel or
correct the prediction. Clients render their own distance/accessibility LOD rather than replicating bones,
particles, or audio phase.

Crowd reactions and ambient microbehaviors are coordinated by a Match-owned fixed-rate scheduler over packed
guest data and spatial buckets. Traits, needs, emotion, group context, environment, witnesses, cooldown, and
priority combine into a small number of semantic decisions; nearby presentation expands them into look,
gesture, voice, animation, and prop interaction. There is no heavy processing or full behavior tree per
guest. Under load, cosmetic tiers degrade before path, queue, money, capacity, cleanliness, or satisfaction
semantics.

Persistence stores only consequences that still matter after reload: component/cover state, wear, temporary
repair, bin fill, carried semantic item, guest trait when it changes behavior, or a selected end-of-day story.
Footsteps, blinks, particles, transient voice variants, and animation phase are reconstructed locally.

Feedback systems have explicit audio/VFX/reaction budgets so repeated cues cannot mask voice, teammate pings,
faults, or safety. Color is never the only state channel; camera shake, bob, flashes, and repetitive cues
respect settings. Incorrect world truth—invalid orientation, clipping, navigation, queueing, or seating—is
fixed before stylized exaggeration is added.

## Coordinates

The GDD uses X/Y for the ground plane and Z for height. Godot uses X/Z for the ground plane and Y for
height. `GddCoordinates.to_godot()` is the only canonical conversion:

```text
Godot = (GDD.x, GDD.z, -GDD.y)
```

## Simulation

GDD section 37.4 defines release-scale tier targets. They are not all implemented by the Gate 1 slice.
The distinction is explicit here so target rates are not mistaken for measured runtime behavior:

| System | GDD target (Near / Far / Aggregate) | Gate 1 implementation |
|---|---|---|
| Ride state | 20 / 10 / 2 Hz | One host-authoritative 20 Hz semantic tier; moving phase replicates at 10 Hz |
| Guest movement | frame / 10 Hz / path ETA | One centralized 80-guest tier; frame presentation and 10 Hz network snapshots |
| Guest needs | 4 / 1 / 0.2 Hz | 4 Hz for every active Gate 1 guest |
| Staff | 10 / 2 / 0.5 Hz | Scene actors update on the physics step; assignments reevaluate every 2 s; no distance tiers |
| Power | 4 / 4 / 4 Hz | Fixed 4 Hz host simulation |
| Economy | event-driven | Event-driven |
| Cleanliness | 2 / 0.5 / 0.2 Hz | Service/use events and physics-step timers; no distance tiers |
| Weather | 1 / 1 / 1 Hz | Host duration countdown per frame; reliable state changes and join snapshot |

The centralized crowd architecture avoids one semantic processing node per guest. Full, reduced, and
aggregate representation tiers remain release-scope work. When introduced, tier changes must preserve
money, queue ownership, capacity, and outcomes as required by GDD sections 37.5 and 38.9.

The vertical-slice composition adds regular scene-owned match systems for weather, construction, upgrades,
power, finance, and persistence. Build catalog entries and ride parameters are typed Resources; runtime
nodes own behavior and semantic state. This follows the local Godot guidance that Resources are data
containers and feature scenes should remain independently instantiable.

## Multiplayer boundary

Commands describe player intent and carry transaction IDs. The host validates guards and emits semantic
events. Clients do not authoritatively set cash, construction state, ride states, guest choices, inventory,
power, events, or persistent object ownership.

The first transport is ENet through Godot high-level multiplayer. Steam lobby/P2P is an adapter milestone,
not a dependency of gameplay code.

The ENet smoke harness starts one host and two clients and is designed to exercise Carousel repair and
power, acknowledged passenger boarding, 10 Hz moving-phase presentation, remote avatars, client-submitted
construction, host-only guest/service/staff semantics, non-default rain, daily finance, and an upgrade.
A successful run requires all three processes to converge on the asserted state with empty stderr; the
result belongs in test output, not as a permanent claim in this architecture document. Clients disable
their local operations simulation: the host sends interpolated crowd snapshots at 10 Hz, service/staff
semantics at 2 Hz, and a reliable full snapshot on join. Economic mutations and persistent IDs remain
host-owned.

A separate bounded harness covers a client disconnect/reconnect and a controlled host quit with an
isolated save. Neither harness injects latency or packet loss, and a single run cannot establish the GDD's
statistical join-success, crash-free-session, latency, or desync thresholds. Those remain measured evidence
requirements.

The shared vertical-slice objective board is also host-owned. Claims and progress replicate reliably,
unfinished claims are released when a peer disconnects, and the semantic progress is persisted without
binding a save to transient ENet peer IDs.

Passenger boarding is requested as a host-validated ride command and completed locally only after a reliable
acceptance reply assigns a seat. The local player controller follows a ride-owned motion anchor during the
cycle and detaches at the authored exit marker on normal unloading, after the emergency safe-stop delay, or
on host disconnect. Exact-target, expiring transfer grants prevent seat/exit corrections from becoming a
general teleport permission. The ride state machine remains the sole authority for dispatch timing; only
the transient moving phase is client-predicted and corrected at the GDD-prescribed 10 Hz.

The generator starts offline in a fresh vertical-slice session. Its physical panel submits a validated
client intent; the host owns source/breaker state and replicates reliable transitions plus 4 Hz load
snapshots. The utility cart uses host-owned driver assignment and motion, validated 20 Hz inputs, 10 Hz
transform snapshots, and automatic crowd-proximity braking.

## Persistence boundary

Only the offline game or multiplayer host may write and load saves. Saves contain semantic state rather
than transient animation/physics state, are encoded with Godot native type metadata, and are committed by
temporary-file rename. See `docs/save-format.md` for slots, recovery, and migration rules.
