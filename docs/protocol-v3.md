# JSON protocol v3 (M2)

Versions 1 and [2](protocol-v2.md) are still supported. Version 3 adds a
restricted two-player game loop above the verified M1 object/zone model.
It accepts trusted full snapshots; it does not prove reachability from a
legal opening hand or authorize a player to submit the entire snapshot.
The host must own the authoritative state and authorize each actor.

## Request and result

Every request contains `"version":3`, `"operation"`, `"state"` and a
nonnegative `"fuel"`. An `act` operation also includes an `"action"`.

| Operation | Behavior |
| --- | --- |
| `act` | Apply one legal player action, then run up to `fuel` automatic ticks. |
| `advance` | Run up to `fuel` automatic ticks from the supplied snapshot. Stop at input, choice, or game over. |

Successful output has `version`, `status`, `state`, and `events`. Status is
one of `inputRequired`, `choiceRequired`, `gameOver`, or `suspended`.
The state cursor describes precisely which input or automatic operation is
next. With `fuel:0`, an action can still be committed, but no automatic tick
is executed. `advance` at a priority or choice cursor returns that cursor
unchanged. A suspended snapshot plus additional fuel resumes the same
deterministic computation; suspension is not a game outcome.

[`examples/play-cast.json`](../examples/play-cast.json) is an executable
request for a demonstration sorcery. Run:

```sh
lake build --wfail
.lake/build/bin/mtg < examples/play-cast.json
```

The result is `choiceRequired`; the source is still in hand. Feed the
returned state into an `act` request with `commitCast`, then pass priority
with each player in order. The example opponent has life 3 and the
demonstration spell causes that opponent to lose 4 life. Resolution produces life −1 and a
graveyard move, then the next SBA tick declares the active player the
winner. The regression suite drives this entire sequence through the
actual process, including suspension between these two ticks.

## Snapshot

| Field | Representation |
| --- | --- |
| `game` | The version 2 `GameState` (life, allocator, ordered current objects). |
| `turn` | `{number, active, step, landPlayed}`; positive number, player ID, step name, normal one-land allowance used. |
| `cursor` | A tagged object as described below. |
| `catalog` | Array of `{definitionId, profile}`; unique IDs and explicit supported semantics. |
| `mana` | `{p1, p2}` pools, each with six nonnegative fields. |
| `tapped` | Unique current IDs of tapped battlefield lands. |
| `stack` | Top-first array of `{object, target}` matching the M1 stack zone exactly. Target is a nullable player ID. |
| `failedDraw` | Null or active player's ID following a failed draw. A non-null marker requires the draw step, empty active library, empty stack and mana pools, and either the active player's pending `checkSba` with `passed:false` or a matching terminal outcome. |

All array and mana fields are required, even if empty/zero. The base
`game` snapshot uses the [version 2 encoding](protocol-v2.md). A mana pool
has `white`, `blue`, `black`, `red`, `green`, `colorless`, each a natural
number.

Unlike v2, all v3 objects must be counter-free. Counter effects (including
stun counters and their untap replacement effect, CR 122.1d) are outside
the M2 executable subset and rejected with `invalid_state`.

The supported step names in order are `untap`, `upkeep`, `draw`,
`precombatMain`, `beginningCombat`, `declareAttackers`, `endCombat`,
`postcombatMain`, `endStep`, `cleanup`. The first player's first turn
skips the draw step; empty combat skips blockers and damage. Creatures and
nonempty combat are not included in the M2 catalog.

### Cursors

| `type` | Additional fields | Meaning |
| --- | --- | --- |
| `beginStep` | none | Automatic turn-based action and preparation. |
| `checkSba` | `player`, `passed` | Perform all supported loss tests, then grant priority if the game continues. |
| `priority` | `player`, `passed` | Player input; `passed` indicates the opponent passed immediately before this priority. |
| `resolveTop` | none | Resolve exactly one top stack spell. |
| `chooseCast` | `player`, `source`, `passed` | Pre-cast target/payment negotiation. |
| `chooseDiscard` | `player`, `count` | Cleanup discard selection. |
| `finishCleanup` | none | Automatic SBA check and turn advancement. |
| `gameOver` | `outcome` | `{type:"winner",player:"p1"}` (or p2) or `{type:"draw"}`. |

## Supported card profiles

The `definitionId` on each M1 card must match a catalog entry. This is a
declarative **supported subset**, not an Oracle card parser or complete card
database. Basic lands use `cardTypes: ["Land"]`; instant and sorcery
profiles use the corresponding single type. The catalog is authoritative
for supported behavior; the descriptive characteristics are not executable.

```json
{ "type": "basicLand", "mana": "black" }
```

`mana` is one of the six mana kinds. These lands have only a tap-for-one
mana ability. They do not use the stack.

```json
{
  "type": "lifeSpell",
  "spell": {
    "speed": "sorcery",
    "cost": {
      "generic": 1,
      "required": { "white": 0, "blue": 0, "black": 1, "red": 0, "green": 0, "colorless": 0 }
    },
    "target": "opponent",
    "instructions": [
      { "recipient": "target", "effect": { "kind": "loseLife", "amount": 4 } }
    ]
  }
}
```

`speed` is `instant` or `sorcery`; `target` is `none`, `player`, or
`opponent`. Instructions are ordered life gain/loss (not damage) with
`recipient: "controller"` or `"target"`. A targeted profile must actually
use its target; a nontargeted one cannot. Every instruction is executed
before the spell's final zone change and the next SBA check.

## Actions

Each action is a tagged object with a `player` field.

| `type` | Additional fields | Behavior |
| --- | --- | --- |
| `pass` | none | Pass current priority. Two consecutive passes resolve one top spell or advance an empty-stack step. |
| `playLand` | `source` | One land per turn, active main, empty stack, current priority. |
| `activateMana` | `source` | Untapped controlled basic land; immediate mana, no stack entry. Also available while negotiating a cast. |
| `requestCast` | `source` | Check hand and timing; request a target/payment without moving the card. |
| `commitCast` | `target`, `payment` | Validate target and exact available payment, move to stack, spend mana and retain priority after SBA. |
| `cancelCast` | none | Cancel the pre-cast negotiation. No actual spell has been cast. Already activated mana abilities remain performed. |
| `discard` | `cards` | Exactly the requested unique current hand IDs. Supply bottom-to-top order for the discarded group's graveyard placement (last listed is top). |

Here `target` is null for a nontargeted spell and otherwise a player ID.
`payment` lists six kinds of mana to spend: required colored/colorless
mana must be included and the remaining amount exactly equals generic
cost. Mana abilities may be activated before committing the spell; casting
and payment otherwise commit atomically in this restricted model. A
`requestCast` is protocol-level input negotiation, not a partial execution
of all CR 601 casting substeps. Opponents cannot take actions during it.

## Trace, errors, and scope

`events` contains typed trace wrappers `{event, rules}`. `event` encodes
the named Lean `TraceEvent` constructor and fields; `rules` is an array of
rule numbers from the [pinned CR revision](rules-baseline.md). The trace
includes zone changes with old and new object IDs, choice requests,
payments, life effects, SBA and priority. Negotiation events reference
the corresponding casting boundary but are not separate MTG game actions.
Do not expose raw trusted snapshots, hidden hand/library IDs, or traces
to arbitrary players.

Invalid input or action returns version 3 `status:"error"`, a stable
`code`, `message`, and process exit `1`, without a partial state.
Codes distinguish `invalid_request`, `invalid_state`, `wrong_cursor`,
`wrong_player`, `object_not_found`, `illegal_land`, `illegal_mana`,
`illegal_cast`, `illegal_target`, `illegal_payment`, `invalid_discard`,
and internal `primitive_failure`/`invalid_transition`. Unknown/malformed
JSON remains handled by the existing protocol error envelope.

SBA currently covers only life ≤ 0 and attempted draw from an empty
library; simultaneous loss is a draw. Trigger processing, replacements,
damage, other SBAs, mana restrictions, complex costs, true casting
substep rollback, creatures/combat, nonmana activated abilities, opening
hands and format-specific rules are not implemented in this milestone.
