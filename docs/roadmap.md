# Delivery roadmap

The full GDD remains the product target, not the current implementation state. Work is gated to control the
scope and technical risks identified in GDD sections 40–42. Checked items below mean the corresponding
candidate path exists in source; they do not substitute for the technical and human evidence listed at the
end of Gate 1.

## Gate 0 — core proof (implemented baseline)

- [x] Typed project foundation, data conventions, tests, debug overlay, and save schema.
- [x] First-person movement and prioritized interaction.
- [x] Greybox park, generator, Carousel, one diagnosable fault, 15 guests, abbreviated debug day.
- [x] Profit/report loop, save/reload, and two ENet clients with host-authoritative ride sync.

## Gate 1 — vertical slice (technical paths exist; gameplay proof rejected)

The 2026-07-22 diagnostic playtest found a fundamental interaction failure: ride and service systems choose
their own next action and reduce manual play to repeated `E` presses at one point. FTUE alone cannot repair
that loop. Decision `PC-DESIGN-001` in `docs/flow-and-choice-principles.md` is now a blocking Gate 1
contract. Decision `PC-DESIGN-002` in `docs/fun-and-juice-principles.md` makes fun, social readability,
feedback, and state-driven microdetails part of implementation rather than a later polish pass.
The second diagnostic rejection showed that fourteen separate hotspots can still be one repeated verb.
Decision `PC-DESIGN-003` in `docs/friendslop-action-principles.md` therefore also requires embodied action,
one shared physical problem, useful social friction, and causal recoverable mistakes. Both diagnostic
sessions are baselines, not successful external iterations.

Carousel 2.0 is rejected as a player-facing exemplar. Its authority, persistence, authored queue/seats,
component feedback, witness-reaction, and pre-dispatch cancellation foundations remain useful, but its
control walls, repeated `E` checklist, fake tool selection, and dead traversal do not count as gameplay.
Carousel Incident 3.0 is an automatically verified source candidate, not an accepted replacement. The
latest design review found that continuing to guess inside the production Carousel would confound action
quality with traversal, instructions, park systems, and presentation. Further integration is frozen while
the isolated Interaction Lab compares three genuinely different physical grammars under `PC-RND-001`.

- [x] Exact 120 × 90 m map and GDD landmark coordinates.
- [x] Carousel and animated Pirate Ship with shared ride-state framework.
- [x] Drink Kiosk, Toilet, Workshop, manually started Generator, entrance/service gates, and utility cart.
- [x] Phase-driven population up to 80 guests, three staff types, one rain event, and one ride fault.
- [x] Three instant-build blueprints: bench, trash bin, and park lamp.
- [x] Complete 20-minute day, daily wages/maintenance/power report, and a choice of two reinvestments.
- [x] Host-authoritative ENet smoke harness for rides, guests, services, staff, weather, upgrades,
  construction, power, and daily finance.
- [x] Interpolated remote player avatars with server-validated transform relay.
- [x] Co-op objective claiming, shared progress, persistence, and disconnect claim release.
- [x] Playable passenger seats on both rides with host-authoritative boarding and automatic unloading.
- [x] Establish physical-component interaction, tools/items, host-owned procedure state, persistence, and
  parallel per-socket co-op claims as foundations; the rejected Carousel 2.0 verb grammar is not accepted
  merely because these technical paths exist.
- [x] Add the reusable feature-local feedback contract: typed lifecycle events and feedback definitions,
  safe local prediction, world/object/social response, variant/cooldown/accessibility budgets, and no global
  event bus. Prove it on Carousel rather than generalizing an untested framework.
- [x] Implement and automatically verify the Carousel Incident 3.0 source candidate: compact shared machine
  bay, forward/reverse jog, visible fault-tag and lock-pin timing, alternating ratchet/slip recovery,
  reliable physical belt feed, one service-to-entry transition, and world-readable payoff.
- [x] Build the isolated Interaction Lab with deterministic `Running Balance`, `Suspended Motor`, and
  `Living Belt` candidates, exact Flow/Choice and Fun/Juice cards, causal bounded failure responses, and no
  dependency on the main scene, economy, save, or network. Human recovery timing remains unproven.
- [ ] Compare all three Interaction Lab candidates with the human protocol in
  `docs/design/interaction_lab_v1.md`; automated completion must not be reported as fun evidence.
- [ ] Integrate only a candidate that clears every reject boundary, then prove the resulting Carousel in
  blind human play: discovery, complementary roles, enjoyable causal mistakes, active recovery, readable
  consequences, and voluntary performative play.
- [ ] Rebuild Drink Kiosk as the second exemplar: physical order/preparation/handoff/rear-stock/ice/CO2
  work, a real service-versus-restock decision, cup/fill/ice/CO2 feedback, guest/queue reactions, recoverable
  mistakes, and parallel front/rear work.
- [ ] Prove that the same interaction contract works on Pirate Ship, individual Toilet stalls, Generator
  breaker/intake, and Workshop terminal/bins/benches without returning to a universal button.
- [x] Fix the diagnostic spatial blockers in the Carousel slice: upright/path-following guests, authored queue and seat sockets,
  and host-authoritative pre-dispatch passenger cancellation.
- [ ] Add a centralized, tiered Gate 1 guest-reaction set around Carousel/Kiosk: emotion posture/look,
  group waiting, queue idle variation, ride/service response, a physical drink-to-bin lifecycle, and one
  trait-driven environmental behavior without per-guest processing nodes.
- [ ] Make player actions readable to teammates and make Utility Cart discoverable and satisfying: visible
  tool/carry/action pose, spatial ping/claim feedback, signed parking landmark, wheel/body/audio/safety response,
  and a clear exit before adding more vehicle content.
- [ ] Turn the existing end-of-day report into a minimal social artifact by selecting at least one headline
  or detail from events that actually happened during the shift; do not author a fake fixed anecdote.
- [ ] Build FTUE only after the interaction exemplars pass their focused human test; it must teach
  action → world response → guest/social response and consequences without prescribing one mandatory path.
- [x] Current working tree passes the Godot 4.6.3 headless/unit suite, exact guest/save checks, and
  service/power/construction-prop integration checks.
- [x] Current working tree passes the standard ENet convergence and reconnect/controlled-host-quit
  harnesses with one host and two clients.
- [ ] Artificial latency and packet-loss coverage remains required by the repository verification rules.
- [x] Visible Windows benchmark recorded at 1920 × 1080 using the explicit Compatibility Medium profile:
  1981/1981 frames within 16.67 ms on the current development laptop.
- [ ] Repeat the benchmark on the designated minimum-target PC; the current RTX 4070 Laptop GPU result is
  not a minimum-spec claim.
- [ ] Two meaningful external playtest iterations measured against every GDD §40.5 success criterion and
  §40.6 kill criterion plus all three project contracts in `docs/flow-and-choice-principles.md`,
  `docs/fun-and-juice-principles.md`, and `docs/friendslop-action-principles.md`.

Per GDD §40.4, Gate 1 does not include campaign acts, a custom coaster, large-scale terrain editing, 600
guests, full cosmetics, console controls beyond the baseline, public matchmaking, complex events, or full
localization. Their absence is intentional and none should be inferred from the candidate checklist above.

## Gate 2 — Early Access MVP

- 180 × 140 m, six rides, seven buildings, 200 guests, six events.
- Reputation 0–3, 1–4 players, 8–12 hours of progression, Steam services and cloud saves.

## Gate 3 — full release

- Complete five-act campaign and full 360 × 280 m park.
- Eleven rides, fourteen building types, 600 guests, themes, accessibility, localization, and optimization.
- Custom coaster is scheduled only after the reusable ride framework and content-cost gate pass.
