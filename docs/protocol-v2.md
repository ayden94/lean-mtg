# JSON protocol v2 (M1)

The engine is a deterministic stdin/stdout process. Each invocation accepts one
UTF-8 JSON request and writes one JSON response. Version 1 remains the
isolated life-effect prototype. Version 2 operates on a trusted full ordinary-card
snapshot, not on an arbitrary player's untrusted view of a live game.

## Operations

| Operation | Additional input | Output on success |
| --- | --- | --- |
| `step` | `action` | `state`, `events` (one event) |
| `replay` | `actions` (ordered array; may be empty) | final `state`, chronological `events` |
| `view` | `viewer` (`"p1"` or `"p2"`) | baseline `view` for the selected player |

Each request includes `"version":2`, an `"operation"` and `"state"`.
Replaying an empty action array validates a snapshot and returns it unchanged.
The [move example](../examples/move-card.json) contains an ordinary face-up
card snapshot, including ownership, controller, base characteristics and
counters. The `state` returned from a successful transition can be used as a
subsequent request's `state`.

### Snapshot

- `life`: the v1 two-player signed life totals.
- `nextObjectId`: a natural number strictly greater than every active object ID.
- `objects`: an array of current objects; restricting it to a zone gives
  that zone's top-to-bottom order. Global interleaving of distinct zones has
  no game meaning and can change during a shuffle.
- Each object has numeric `id`, `card` (numeric physical `id`, `definitionId`,
  `owner`, `characteristics`), `zone`, nullable `controller`, and `counters`
  (array of `{kind, amount}` with distinct nonempty kinds and positive amounts).
- Player IDs are `"p1"` and `"p2"`. IDs are natural numbers; physical card
  IDs are distinct from current object IDs. The two namespaces need not use
  globally disjoint numbers.
- Zones are tagged objects: `{"type":"library","player":"p1"}`, `hand`
  and `graveyard` with a player, or `battlefield`, `stack`, `exile`, `command`
  without one. Only the owner's library, hand, or graveyard may contain their
card. Only stack and battlefield objects have a controller.
- `characteristics` has a nonempty `name`, array-valued fields `colors`,
  `colorIndicator`, `supertypes`, `cardTypes`, `subtypes`, `abilityRefs`, and
  nullable `manaCost`, `rulesTextRef`, `power`, `toughness`, `loyalty`,
  `defense`. These are base descriptors only; an opaque string reference
  does not execute any card text. Arrays must be present even when empty.

### Ordinary zone movement

```json
{
  "type": "move",
  "source": 4,
  "destination": { "type": "graveyard", "player": "p2" },
  "placement": "top",
  "controller": null
}
```

The source is the **current** object ID, not the physical card ID. The new object
gets the allocator's next ID; its physical card and owner are retained and
its counters are cleared. `top` inserts at the top of the destination; `bottom`
is supported only for libraries. A controller is required for stack/battlefield
destinations, and absent otherwise. This primitive assumes the caller has
already determined that the move should happen: it does not validate spell
casting, costs, timing, replacement effects, or other action legality.
For a hand, library, or graveyard the destination must already be the owner's
zone. CR 400.3 redirection belongs to the future higher-level effect resolution;
this primitive rejects an unnormalized destination rather than executing it.

The returned `moved` event contains `oldId`, `newId`, `cardId`, `fromZone`
and `toZone`; these are full trusted-engine events, not player-visible events.

### Recorded shuffle

```json
{ "type": "shuffle", "player": "p1", "order": [2, 1] }
```

`order` must contain exactly the current IDs of that player's library in
the desired top-to-bottom order. The engine checks the supplied permutation,
does not sample randomness, and leaves every other zone's order unchanged.
The external caller must provide a correctly sampled outcome or a recorded
replay outcome. No claim about randomness quality is made by the engine.

### Errors and visibility

Success: exit code `0`, `status: "success"` and the requested output. Error:
exit code `1`, `status: "error"` and a `code`/`message`:

- `invalid_request`: wrong JSON shape or unsupported operation/action.
- `invalid_state`: a snapshot violates structural state invariants.
- `object_not_found`: current object ID does not exist, including stale IDs.
- `invalid_move`: the requested primitive violates the supported move constraints.
- `invalid_shuffle`: missing, repeated, extra or foreign library IDs.

Execution errors in a `replay` also specify zero-based `actionIndex` (zero for
an invalid initial snapshot, even when the action array is empty). A failed
replay returns no partial snapshot. Unparseable JSON has no readable version,
so it uses the existing `invalid_json` error envelope.

The full snapshot and events include private data and must stay on the trusted
side. `view` omits library identities/order, opponent-hand identities and
persistent physical card IDs; it retains life, publicly known zone sizes and
baseline visible objects. It does not implement look/reveal permissions,
historical knowledge, face-down cards or authorization of the viewer parameter.
An application must authenticate the viewer before serving this projection.
