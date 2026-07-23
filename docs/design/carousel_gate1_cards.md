# Carousel 2.0: Gate 1 design cards

**Status:** rejected as a player-facing proof on 2026-07-22 after human feedback. The authority,
save/network, queue/seat and feedback foundations remain reusable, but the hotspot/checklist interaction
is superseded by [`carousel_incident_v3_cards.md`](carousel_incident_v3_cards.md) and `PC-DESIGN-003`.  
**Scope:** the Carousel manual repair and operation proof required by `PC-DESIGN-001` and
`PC-DESIGN-002`. These cards describe the greybox acceptance target, not final production art.

## Flow / meaningful-choice card

1. **Visible state.** The ride communicates its state through the service disconnect, two latches,
   hatch, belt, fault beacon, interlock lamps, entry gate and restraint bank. Text can explain a
   state, but is not its only representation.
2. **Nearest clear goal.** A faulted Carousel must be made safe, diagnosed, repaired, reassembled
   and proven by an empty test before it can carry guests.
3. **Physical zones and tools.** The operator panel, scanner socket, service disconnect, left and
   right latch, hatch handle, tensioner, replacement-belt socket, test control, entry gate,
   restraint control, dispatch control, emergency stop and passenger station are separate
   ray-targets. A carried Drive Belt is obtained from the Workshop; the tension route uses the
   visible wrench/tool already held by the player.
4. **Player decision.** Once the hatch is safely open and the fault identified, the player chooses
   either to tension the existing belt or install a carried replacement. The game exposes both
   component actions and never calls a generic “do next step” API.
5. **Why both approaches are viable.** Tensioning is available immediately and restores operation
   faster, so it is useful during a growing queue or when no spare is nearby. Replacement costs a
   spare and a Workshop trip, but restores full reliability.
6. **Consequences.** A tension repair leaves visibly patched belt condition and a documented,
   deterministic future-fault risk. A replacement consumes one authoritative inventory item,
   installs a visibly new belt and removes that extra risk. Exact durations, condition and risk
   live in a typed Resource.
7. **Feedback per step.** The disconnect moves and changes the power lamp; latches rotate; the hatch
   opens; scan pulses reveal the belt; tension changes belt slack and tool motion; replacement puts
   the carried part in the socket; reassembly moves every component back; test/dispatch changes
   interlock lights, motor motion and localized sound. Rejections pulse the blocked component and
   name the unmet guard.
8. **Self-selected intensity.** A novice can scan, fetch a spare and use the reliable route. A
   player who understands the symptoms can prepare the service bay in parallel and choose the
   quicker temporary repair. Neither route bypasses safety interlocks.
9. **Pause, delegation and co-op.** The semantic procedure can be left between committed steps.
   Another player can fetch the belt while one diagnoses; the two latches are independent sockets;
   operation controls and service components do not share a universal lock. One socket has one
   host-owned claim, while different sockets remain usable in parallel.
10. **Error, cancellation and persistence.** Releasing an in-progress hold cancels without commit.
    A disconnect releases its socket claim. Save/load restores only committed component positions,
    repair choice, belt condition and ride state; transient animation/audio restart from semantic
    state. Boarding can be cancelled with the physical interaction action before dispatch, but not
    while the ride is moving.

## Fun / Juice Card

1. **Fantasy.** “We opened a real machine, understood what was wrong and brought our Carousel back
   to life while the park watched.”
2. **Core problem.** Read a causal safety chain, distinguish diagnosis from access, and decide
   whether current time pressure justifies a temporary repair.
3. **Choice.** Tension now versus replace reliably; after repair, the operator also chooses when a
   non-empty loading phase is worth dispatching instead of waiting for more riders.
4. **Fun mix.** People/Fellowship is primary through parallel stations and visible help. Hard
   Fun/Challenge comes from diagnosis and prioritization, Easy Fun/Discovery from readable moving
   components, Serious Fun from restoring a living park, and Sensation from machinery feedback.
5. **SDT check.** Autonomy is the repair and dispatch choice; competence is learning the interlock
   chain and symptoms; relatedness is the visible division of work and the queue’s response.
6. **Action feedback.** Anticipation uses beacon, localized rattle and slack belt. Active work uses
   tool movement, part movement and short progress feedback at the component. Commit uses a
   distinct mechanical click/chime and changed world geometry. Rejection uses a low-intensity red
   pulse plus text/caption; it never fakes a successful movement.
7. **World consequence.** Component transforms and belt material change immediately. Later,
   temporary repair affects reliability; successful test enables loading; dispatch moves the ride
   and changes guest state/economy.
8. **Social surface.** A teammate sees the occupied socket, working pose, open service bay,
   installed/absent part and interlock lamps. They can fetch the belt, take the other latch, operate
   the gate or wait to board.
9. **Failure and recovery.** An unsafe ordering is rejected at the responsible component. A
   temporary repair may later produce the same legible belt symptom and a short recovery episode;
   it cannot corrupt the save or bypass an interlock.
10. **Variation and escalation.** Carried-part availability, queue pressure, co-op presence and
    prior temporary repair change the best approach. The first successful restart gets the
    strongest response; repeated operation uses restrained variations and cooldowns.
11. **Microdetail ledger.**
    - Anticipation: beacon pulse, belt rattle, nearby guests briefly look toward the service bay.
    - Contact: switch/latch/hatch/tool motion starts at the physical point.
    - Progress: scan glow and tool oscillation show work without relying on a HUD bar.
    - Success: belt becomes taut/new, interlocks step from blocked to ready, motor spools up.
    - Partial/failure: the responsible lamp and component pulse; no unrelated random effect.
    - Recovery: the open bay and fault cue remain as a readable shared task.
    - Aftermath: chosen belt state remains visible and serializes.
    - Idle: low-frequency status lamp and restrained mechanical hum.
    - Rare beat: the first successful post-repair test can trigger a short queue cheer, subject to
      visibility and cooldown.
12. **Frequency budget.** Safety/fault cues have highest priority. One repair completion cue can
    play at a time per ride; rejection cues have a short per-component cooldown; queue reactions
    are centrally scheduled and capped. No per-guest process node is added.
13. **Accessibility.** Every color state also has shape/text and component position. Captions
    accompany critical sounds. No camera shake or flash is required; reduced-flash mode can keep
    lamps steady while preserving their icon/state.
14. **Human evidence.** In a blind test, players must identify the service zones, independently
    discover both valid repair branches, explain the tradeoff, and describe at least one visible
    teammate/guest reaction. Completion time alone is not acceptance evidence.

## Greybox acceptance slice

- The old Carousel control panel no longer performs inspection, diagnosis, repair, gate,
  restraint and dispatch as one contextual `E` chain.
- The repair cannot be completed without visiting multiple physically separated components.
- Both repair branches are executable, authoritative, persistent and measurably different.
- Every committed repair/operation step changes a visible object state; key steps also have a
  localized audio/caption cue.
- Queue positions follow an authored path outside solid geometry, and riders occupy authored
  moving seat anchors.
- A player can leave a claimed passenger seat before dispatch with the same physical interaction
  action, independent of keyboard layout because input uses the mapped action rather than text.
- Automated tests prove guards, branch consequences, persistence, duplicate intent rejection and
  seat/queue mapping. Human playtest remains required before Gate 1 can be declared passed.
