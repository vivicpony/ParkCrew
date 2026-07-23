# Spatial interaction foundation

This folder is reusable infrastructure for physical feature-owned interaction points. It has no direct
player-visible behavior and therefore does not claim to complete either mandatory design card. Every ride,
shop, service, or prop that adopts it must still complete the Flow/Choice and Fun/Juice cards for its actual
actions and presentation.

## Ownership boundary

- `InteractionPoint3D` describes one physical socket and emits an explicitly selected typed
  `InteractionIntent`. It does not choose an action, perform an RPC, or mutate feature state.
- The owning feature controller receives the intent. On the host it validates authoritative actor position,
  permission, exact point/component/action, expected semantic revision, claim, prerequisites, tool/item,
  inventory, and safety interlocks.
- `InteractionTransactionLedger` classifies reliable retries and caches the accepted or rejected outcome.
  A duplicate reuses that outcome; a stale uncached transaction never executes again.
- `InteractionRevision` provides compare-and-commit semantics for an authoritative component/procedure
  scope. A feature may also keep a separate aggregate snapshot revision; do not make an unrelated socket's
  commit invalidate parallel work by sharing one coarse revision guard.
- `InteractionPointClaimRegistry` is instantiated by the owning feature controller. Claims are exclusive per
  point, use caller-supplied simulation ticks, and never block unrelated points.
- `InteractionLifecycle` is a feature-local child. Its typed signals drive a sibling presentation controller;
  it is not an autoload or global feedback bus.

## Host commit order

1. Classify `(actor_peer_id, transaction_id)` in the feature ledger.
2. For a duplicate, resend the recorded outcome. Reject invalid or stale transactions.
3. Resolve the actual `InteractionPoint3D` by `point_id`; never trust a client-supplied node path.
4. Recheck authoritative distance and exact `component_id`/`action_id`.
5. Compare `expected_revision`, then validate permission, semantic prerequisites, safety, tool/item, and
   inventory.
6. Acquire the point claim for held/series/cooperative work.
7. Emit anticipation/start/progress locally and replicate semantic lifecycle data as appropriate.
8. Apply the semantic effect, spend consumables only on successful commit, advance the revision, record the
   outcome, and release the claim when the action is terminal.
9. Emit commit or rejection, recovery when applicable, and observable aftermath. Presentation selects its
   local LOD/accessibility variant from the typed feedback definition.

The transport adapter owns RPC annotations. These Resources and `RefCounted` primitives intentionally do
not make RPC calls; Godot high-level RPCs require a `Node`, and transport must remain replaceable.
