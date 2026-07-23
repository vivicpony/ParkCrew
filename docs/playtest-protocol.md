# Gate 1 external playtest protocol

This protocol determines whether the vertical slice passes the go/no-go gate in GDD sections 40.5–40.6.
The presence of the Gate 1 content from §40.3 does not make the gate successful. Automated tests cannot
decide whether manual work feels satisfying, whether guests make the park feel alive, whether co-op adds
value, whether the game generates player-authored stories and memorable microdetails, or whether a group
voluntarily starts day two. `PC-DESIGN-001`, `PC-DESIGN-002`, and `PC-DESIGN-003` all apply.

## Evidence status before external sessions

| Evidence | Command/procedure | Current-revision result |
|---|---|---|
| Headless/unit and save/load | `tools/verify.ps1` | PASS, Godot 4.6.3; includes spatial interaction, yaw-only orientation, Carousel Incident 3.0 contract, service/power/construction-prop, and complete save integration |
| Carousel 2.0 automated exemplar | Archived regression evidence | DESIGN FAIL; 14 targets and two branches preserved authority/interlocks but still reduced play to a long repeated-`E` checklist and roughly 57 m of mandatory traversal |
| Carousel Incident 3.0 action exemplar | `tools/verify.ps1` plus focused session below | Automated PASS: action routing, authoritative state, recoverable pin/ratchet mistakes, persistence, spatial contract, and operation interlocks; human fun/discovery evidence pending |
| Isolated Interaction Lab | `tools/run_interaction_lab.ps1` and `docs/design/interaction_lab_v1.md` | Automated PASS for determinism, public-input reachability, causal bounded failure responses, and scene lifecycle; public recovery timing is proven only for Running Balance, while comparative human fun/recovery evidence remains pending and does not count as a Gate 1 iteration |
| ENet semantic convergence | `tools/test_network.ps1` | PASS; host + two clients, rain/power/rides/guests/services/staff/construction/economy converged; `.local/network-test/*-20260722-223725-062.log` |
| Reconnect and controlled host quit/save | `tools/test_network_resilience.ps1` | PASS; fresh reconnect peer ID and isolated save readback; `.local/network-resilience/20260722-223735-073/` |
| Visible 1920 × 1080 Medium benchmark | `tools/benchmark_gate1.ps1 12` | PASS on current development laptop: 1978/1979 frames ≤16.67 ms (99.95%); avg 6.065, p95 7.227, p99 7.791, max 23.745 ms; `.local/benchmark/gate1-20260722-224344-694.log` |
| Diagnostic human baseline | Solo first-day session, 2026-07-22 | FAIL: no FTUE; monolithic `E` interaction; no meaningful solution choice; broken guest orientation/navigation/queue/seating; cart undiscoverable |
| Two meaningful external iterations | Session protocol below | Not run |

The automated record above belongs to the uncommitted working tree tested on 2026-07-22. Before an external
session, record a commit identifier and repeat it from that exact revision. The benchmark used Windows,
Godot 4.6.3 Compatibility, the explicit `medium_compatibility_native_1080p` profile, and an NVIDIA GeForce
RTX 4070 Laptop GPU. That machine has not been designated as the minimum-target PC, so this passing sample
does not by itself close the minimum-spec requirement. An ENet smoke run is not a statistical join-success,
crash-free, or desync rate.
- Artificial latency and packet-loss behavior are not covered by the current harnesses and must be recorded
  as missing evidence until such a test is run.

This Gate 1 benchmark covers only the 1920 × 1080 Medium target from GDD §38.1 under vertical-slice load.
It does not validate the 2560 × 1440 High or Steam Deck targets, offline/co-op input latency, per-system
CPU/GPU budgets, scene and draw-call limits, memory/loading budgets, or the full-release stress scenarios
in §38.8. Record those as unvalidated release targets rather than extrapolating from one frame-time run.

## Diagnostic baseline and redesign requirement

The first human baseline exposed a stop-level flaw rather than polish debt. `RideControlPanel`, Drink Kiosk,
and Toilet selected the next valid operation internally and let the player commit it from one point. This
removed the sense of control required by `docs/flow-and-choice-principles.md` and violated the GDD's
component-level repair and service procedures. Splitting the same forced sequence across several `E`
targets is not an acceptable fix.

Do not start a counted Gate 1 iteration until Carousel and Drink Kiosk each provide physical stations,
immediate in-world feedback, and at least one situation with two viable approaches and different measurable
consequences. They must also pass the minimum Fun/Juice shape in
`docs/fun-and-juice-principles.md`: anticipation, active response, commit/rejection, aftermath, social
visibility, feedback budgets, and state-driven guest reaction. FTUE is tested after that focused interaction
proof, not before it.

Carousel additionally must pass `docs/friendslop-action-principles.md`. More buttons, more prompts, or a
longer route are not acceptance evidence. The focused incident must operate on one shared machine, expose
direction/timing/rhythm, let a second player change the method rather than only its duration, accept a safe
mistake as a causal world event, and make recovery active and shorter than five seconds.

Before another production Carousel session, compare the three isolated action grammars using
`docs/design/interaction_lab_v1.md`. This is an R&D screen, not an external Gate 1 session: it selects what
is worth integrating and cannot prove the park loop, FTUE, economy, NPC life, network play, or day-two pull.

## Session setup

- Two players, one host and one client, on separate PCs when possible.
- Do not explain the economy loop beyond the visible controls and shared objectives.
- Play one complete 20-minute day without `F8`; allow another day to start if the group chooses it.
- Record crashes, disconnects, join failures, incorrect ride states, and save/load failures.
- After play, ask each player separately what the game is about and which task they enjoyed least/most.
- Do not explain the available repair or service strategies. Ask afterward what alternatives the player
  perceived, which one they chose, and why.
- Record every distinct interaction point used, chosen strategy, consequence noticed, voluntary repeat,
  delegated/automated task, and period of unchosen idle waiting.
- For Carousel, timestamp the first diagnosis input, first forward/reverse jog, pin attempt, first ratchet
  stroke, repair commit, empty test, and arrival at the entry gate. Record input verbs separately from
  hotspots and measure dead traversal rather than treating distance as content.
- With consent, record voice and video. Mark unprompted help, role changes, performative play, laughter,
  joking blame, frustration aimed at the rules, silence caused by waiting, and incidents retold later.
- Do not ask players to look for microdetails during play. Afterward ask which two small behaviors, sounds,
  motions, object states, or NPC reactions made the park feel alive and which cue became repetitive.
- Ask the group to retell the most memorable event of the shift. Record whether it was authored by an
  objective or emerged from systems/players, and whether the end-of-day artifact represented it truthfully.

Host:

```powershell
& 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64.exe' `
    --path 'D:\Projects\ParkCrew' -- --server
```

Client on LAN (replace the address):

```powershell
& 'D:\Projects\Godot\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64.exe' `
    --path 'D:\Projects\ParkCrew' -- --client=192.168.1.10
```

## Required observations

| Metric | GDD pass threshold |
|---|---:|
| Players who explain “we build and operate our park” unaided | ≥85% |
| Groups completing day one | ≥80% |
| Median time to first operational ride | ≤10 min |
| Groups voluntarily starting day two | ≥60% |
| Players riding as a passenger at least once | ≥50% |
| Groups making an optional park change | ≥40% |
| Groups naturally splitting work | ≥70% |
| Groups using a ping or shared task interaction | ≥50% |
| Groups with at least one observed moment of mutual help | ≥35% |
| Players who can explain where the profit came from | Record pass/fail |
| Players who choose and explain a next investment | ≥70% |
| Any one purchase dominating sessions | ≤70% |
| Average enjoyment | ≥7/10 |
| Crash-free sessions | ≥98% |
| Time at 60 FPS on the benchmark PC | ≥90% |
| Ride-state desyncs | 0 |
| Join success | ≥95% |

### PARK CREW Flow/choice gate

These project thresholds supplement, rather than replace, the GDD table above.

| Metric | Project threshold |
|---|---:|
| Players correctly explaining the main physical zones after one use | ≥80% |
| Players naming their chosen strategy and its tradeoff | ≥70% |
| Any one strategy dominating contexts where both are viable | ≤80% |
| Players voluntarily repeating at least one manual operation after its required example | ≥50% |
| Groups using different stations of one object in parallel | ≥70% |
| Core operations completed entirely from one universal interaction point | 0 |
| Normal-play modal questions asking the player to select difficulty/pace | 0 |
| Periods of unchosen idle waiting with no useful parallel action | 0 |
| Core repair verbs used in the first 30 seconds of active Carousel work | ≥3 |
| Mandatory repair route containing Service → Entry → Service backtracking | 0 |
| Safe pin/ratchet mistakes recovered from without reset or item loss | 100% |
| Median recovery time from a Carousel micro-mistake | ≤5 s |
| Players who can explain the cause and correction of a Carousel miss | ≥80% |
| Groups where the second player changes the Jog/Pin or Ratchet method, not only speed | ≥70% |
| Service/operator walls made of interchangeable prompts | 0 |

The post-session interview must distinguish performance from enjoyment. A fast completion does not prove
Flow, and a mistake does not prove excessive difficulty. Ask when the player felt bored, overwhelmed, in
control, interrupted, or eager to try a different approach.

### PARK CREW Fun/juice/social-story gate

These thresholds operationalize `PC-DESIGN-002`. A particle, sound, animation, laugh, or completed objective
does not pass a row by itself; the observer records what system and social dynamic caused it.

| Metric | Project threshold |
|---|---:|
| Core actions whose only result is HUD/text/number change | 0 |
| Core actions with no immediate local response or observable world change | 0 |
| Players correctly reading Carousel/Kiosk state from the world with HUD hidden | ≥80% |
| Players recalling at least two unprompted state-driven microdetails after the day | ≥70% |
| Groups retelling at least one unplanned shared incident from the shift | ≥70% |
| Groups showing unprompted help, role change, performative play, or recoverable shared mistake | ≥70% |
| Players rating autonomy, competence, and relatedness at least 7/10 each | ≥70% |
| Counted sessions with a guest visibly tilted/lying in normal locomotion or queue, clipping through solid geometry, or standing inside a ride instead of an authored seat | 0 |
| Critical fault/safety/teammate cue masked by ambient, repeated juice, or voice processing | 0 |
| Players calling a repeated cue annoying before the end of one day | ≤10% |
| End-of-day story artifact that claims an event which did not semantically happen | 0 |

Also record four densities without inventing a universal target before the first two iterations: response
latency, meaningful opportunities, visible consequences, and social prompts. Mark every active interval in
which the player has no response, observation, decision, parallel action, or social reason to wait. Deliberate
quiet—watching the park, planning, talking, or choosing a breather—is not dead time.

The candidate source includes shared objectives, construction, both rides, passenger riding, one fault,
rain, up to 80 guests, daily finance, save/load, and reinvestment. The session must confirm these paths are
playable and discoverable without developer intervention. The co-op interaction threshold can be evaluated
through shared-objective claiming; ping usage is an alternative in the GDD criterion, not a separate Gate 1
requirement. Record mutual help separately instead of inferring it from a completed shared task.

## Stop conditions

Do not expand into Early Access production until two meaningful playtest iterations have been evaluated.
After those iterations, revisit or stop the project if any GDD §40.6 condition holds:

- manual work is perceived as chores rather than fun;
- building and operating feel like two disconnected games;
- fewer than 35% of groups voluntarily start day two;
- co-op creates no value compared with solo play;
- NPC guests do not create a strong sense that the park is alive;
- maintaining park state does not scale technically;
- ride operation is interesting only once;
- the production estimate exceeds 30 FTE for 24 months.

Until the observations above exist for two meaningful iterations, Gate 1 is **not passed** and the complete
GDD must not be described as implemented.
