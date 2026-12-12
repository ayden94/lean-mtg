# JSON protocol v4: combo scenarios

Version 4 runs a trusted snapshot within one priority-bearing step. It
models activated and triggered abilities, not a new full-turn format.
Versions 1–3 still accept their existing requests. v3 remains the runner
for its supported turn and spell-casting rules; a v4 `stepEnded` result
does not implicitly become a v3 snapshot.

```sh
lake build --wfail
.lake/build/bin/mtg < examples/combo-mana.json
```

The example activates Basalt Monolith with zero automatic fuel. It returns
`suspended`; submit the returned state with `operation:"advance"` and
positive `fuel` to tap it, apply Mana Reflection to the proposed mana
event, and gain six colorless mana without using the ability stack.

## Request and response

| Key | Value |
| --- | --- |
| `version` | `4` |
| `operation` | `act` (one explicit choice/action, then automatic work) or `advance` (automatic work only) |
| `state` | The complete scenario snapshot below |
| `fuel` | Nonnegative automatic tick budget; a single `act` is still applied at zero fuel |
| `action` | Required for `act`; omitted for `advance` |

Success returns `version`, `status`, `state`, and `events`. The statuses
are `inputRequired`, `choiceRequired`, `suspended`, `stepEnded`, and
`gameOver`. Suspension or an empty-stack step end is not a win or draw.
At a choice or priority cursor, `advance` returns without making a
choice. Events are `{event, rules}` records; concatenate events from
successive requests to recover the trace. Errors exit 1 and return
`version`, `status:"error"`, `code`, and `message` without a partial state.

v4 uses the Lean JSON encoding for new types: a nullary constructor is a
string; a constructor with named fields is an object with a single
constructor key and an object of fields. Structures encode as objects
with the field names defined in `Mtg/Combo/`. For example:

```json
{"activate":{"actor":"p1","source":1,"index":1,"target":null,"payment":{"white":0,"blue":0,"black":0,"red":0,"green":0,"colorless":3}}}
```

Other actions are `pass` (`actor`), `chooseReplacement` (`actor`, `rule`
with `source` and zero-based `index`), `orderTriggers` (`actor`,
`bottomToTop`, a permutation of zero-based pending indices), and
`chooseOptional` (`actor`, boolean `take`). The snapshot's `choose`
cursor provides the waiting choice and its owner.

## Scenario snapshot

- `game`: [v2 structural game state](protocol-v2.md). Cards are not
  used for v4 ability stack slots. Current object IDs change on zone
  moves, physical IDs do not. `nextCardId` is the fresh physical-ID
  allocator for tokens; the M1 allocator supplies fresh object IDs.
- `active`, `step`: active player and a v3 priority-bearing step.
  The scenario starts midstep. Two consecutive passes on the empty
  stack empty mana and return `stepEnded`; no turn-based actions run.
- `catalog`: caller-defined `Profile` records with `definitionId`,
  permanent `kinds`, `baseToughness` for creatures, `indestructible`,
  `token`, optional `enchanted` current creature ID, and ordered
  `activated`, `triggered`, and `replacements` lists. Profiles,
  not card names or descriptive text, define the executable semantics.
- `mana`: v3 six-kind pools for both players. `tapped` and
  `summoningSick` list current IDs; a host initializes them accurately
  for the starting turn. A creature entering the battlefield during
  the scenario is summoning sick. `damage` lists nonzero damage marks
  on creatures.
- `stack`: top-first ability frames with a catalog origin (definition
  and index), activating/triggering player, source ID, nullable target
  and captured triggering damage amount. Own-death frames also record
  their source's last-known counters and exact first graveyard object.
  Frames survive loss of their source. `waiting` holds registered
  triggers not yet stacked.
- `cursor`: `priority`, `automatic`, `choose`, `stepEnded` or
  `gameOver`. Automatic/choice continuations are trusted engine
  output; a host should round-trip them, not construct or patch them.

The host owns the authoritative snapshot, authorizes submissions, and
keeps hidden state private. Structural validation is not a historical
reachability proof. In particular it cannot authenticate a
caller-supplied catalog, stack or continuation.

## Supported semantics and limits

`Mtg/Combo/Effect.lean` defines the typed program. Sequential instructions
may check battlefield presence, tapped state, counter threshold or life
threshold and can ask their controller to perform an optional effect.
Effects change life, add mana, tap/untap, move objects, sacrifice,
destroy, create tokens, put/remove +1/+1 and −1/−1 counters, or deal
ordinary damage. Each effect proposes an event. Applicable
replacement/prevention effects modify it one at a time, each at most
once per proposal, with a choice by the affected player/controller if
several compete. Commit and trigger registration inspect the resulting
event, not the unmodified proposal.

An activation checks the current source, target, exact mana payment and
tap/summoning-sickness requirements. A nonmana ability is put onto the
stack at announcement, before its automatic tap/counter/sacrifice cost
events. Costs and applicable replacements complete before priority. These internal
continuation states may suspend but never grant response priority in
the middle of a cost or resolving ability. In this subset an untargeted,
unconditional single add-mana instruction to the controller is the
supported activated mana ability shape; it does not stack. Other
untargeted activated programs that add mana are rejected rather than
misclassified. Stack resolution checks current target legality, completes
every instruction, then checks supported SBAs before granting priority.

Supported trigger patterns are own damage, own death, and another
creature entering. Death uses the pre-event source for counter guards;
`move` on `source` in an own-death program can use the exact first
graveyard object. If that object is gone, it does not follow the
physical card to another zone. Other object references select current
IDs only; they do not implement general last-known information.
Non-targeted pending
triggers are stacked active player first, then nonactive player; each
chooses their own order if there is more than one. Supported SBAs include
life loss, toughness, lethal damage and indestructible, an invalid
creature Aura attachment, canceling opposing counters, and tokens
ceasing off battlefield. If simultaneous supported SBAs would move
multiple cards to the same owner's graveyard, the runner rejects the
transition rather than choosing a graveyard order for that player.

No general casting, regular turns, multi-target/triggered target
selection, activated timing variants, triggered mana abilities,
continuous layers, combat, legend rule, entry-time Aura attachment,
arbitrary counters, or general Oracle parser. The supported Aura starts
attached; reentry would require a choice outside v4. The tests model
only the fixture-relevant card capabilities and supply the already-made
setup choices. M3 does not adjudicate loops; repeated states in a
scenario remain ordinary states until M4 supplies verified evidence.

## Real-card scenario references

The tests use hand-written ability profiles and names, not a distributed
card corpus or copied card text. Official Oracle references:

| Scenario | Gatherer cards and role |
| --- | --- |
| Exact repeat and growing mana | [Basalt Monolith](https://gatherer.wizards.com/2XM/en-us/232/basalt-monolith) pays its own untap cost; [Mana Reflection](https://gatherer.wizards.com/2XM/en-us/175/mana-reflection) changes the tap output from three to six. |
| Finite then growing | [Devoted Druid](https://gatherer.wizards.com/SHM/en-us/110/devoted-druid) dies to its second minus counter alone; [Vizier of Remedies](https://gatherer.wizards.com/AKH/en-us/38/vizier-of-remedies) modifies the actual cost payment and allows a repeat. |
| Mandatory recurrence | [Stuffy Doll](https://gatherer.wizards.com/CLB/en-us/875/stuffy-doll) is indestructible, and with [Pariah](https://gatherer.wizards.com/CN2/en-us/95/pariah) redirecting damage from the chosen player to the Doll, the resulting damage trigger recurs. Damage marks are retained, not erased to fabricate a repeated state. |
| Response | [Seal of Cleansing](https://gatherer.wizards.com/MKC/en-us/80/seal-of-cleansing) can sacrifice itself to destroy Monolith while Monolith's untap ability is on the stack. |
