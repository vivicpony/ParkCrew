# Save format contract

PARK CREW writes semantic, versioned JSON under `user://saves`. The current schema is `1.0.0`.
The repository encodes through `JSON.from_native()` and decodes through `JSON.to_native()` so Godot
integer values are not silently converted to floats by the JSON number type.

## Durability and slots

- Writes are flushed to a temporary file and atomically renamed into place.
- The previous file is retained as a rollback backup until the rename succeeds.
- Three autosave slots rotate by oldest modification time.
- Five manual slots are available; the save API has a Severity 5 guard, although Gate 1 does not implement
  the full incident pipeline that would drive it.
- The host is the only peer allowed to write or load authoritative state.
- An in-day recovery snapshot is written every 60 seconds.

Autosaves occur at initial preparation, after opening reaches the main shift, and after closing reaches
the summary. The development quick slot is `manual_0` (`F5` save, `F9` load).

## Compatibility

Every document carries a semantic `schema_version` and a stable save GUID. Runtime IDs use
`<SaveGUID>-<Category>-<Increment>`, for example `A7F2-RIDE-000042`. Migrations must be registered as
explicit sequential steps. Unknown minor versions are rejected instead of guessed, and an incompatible
major version is never overwritten.

The base document contains placeholder top-level containers for planned GDD domains: campaign, economy,
objects, paths, terrain edits, inventory, staff, prices, policies, orders, forecast, cosmetics, permissions,
players, guest aggregates, incidents, ID counters, and daily reports. An empty reserved container is not a
claim that the corresponding release-scale system or its persistence has been implemented.

The Gate 1 capture path currently writes:

- both rides: transform, semantic/fault/repair state, installed upgrades, paced-boarding state, occupancy
  revision, and NPC queue/seat ownership;
- Carousel: committed scan/knock diagnosis, service-disconnect, manual-jog detent/direction, alignment-lock
  and recoverable miss counters, linked-latch/hatch, ratchet stroke/direction/slip, replacement-belt,
  gate/restraint/program state, chosen belt-repair branch, belt condition, deterministic temporary-repair
  warning/fault-cycle state, and per-point semantic revisions;
- all guest runtime records: position, target, state, destination, four needs, decision/action timers,
  cooldowns, speed factor and visit sequence, plus aggregate counters;
- three staff records, day phase, economy, finance reports, generator/grid state, and weather timing;
- construction records and supported prop feature state, objectives, and purchased upgrades;
- Drink Kiosk stock and queue/service state, Toilet resources/cleanliness/queue/active visits, and Workshop
  inventory;
- the local player transform and utility-cart transform/context.

Human passenger claims are tied to transient multiplayer peers and are deliberately cleared on restore;
Carousel interaction claims, unfinished hold progress, pin-bounce/ratchet-slip presentation cues, captions,
audio, reactions, animation interpolation, and other presentation/physics state are also transient and
reconstructed from committed semantic state.
Cross-object
queue ownership (guest, ride, kiosk, and toilet) must round-trip as one consistent snapshot; a current
save/load test is required before describing any working-tree revision as verified.

Optional Gate 1 extensions absent from older saves retain their scene defaults. Older guest snapshots that
contain only aggregates use deterministic guest reconstruction instead of inventing queue ownership. Rides
and the local player are required records for the current playable snapshot. No compatibility is promised
for future schema changes until an explicit sequential migration is added.
