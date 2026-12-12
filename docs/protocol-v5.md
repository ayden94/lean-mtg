# JSON protocol v5: checked loops and shortcuts

Version 5 analyzes a [v4 combo scenario](protocol-v4.md) and a caller-supplied
list of **concrete priority actions**. It neither infers card programs from
names nor searches for all possible combos. Versions 1–4 remain available.

## Try it

From the repository root, reuse the checked-in Basalt Monolith and Mana
Reflection scenario with the following four-action segment:

```sh
lake build --wfail
jq '{
  version: 5, operation: "analyze", state,
  budget: {automatic: 100, actions: 4},
  actions: [
    .action,
    {activate: (.action.activate | .index = 1 | .payment.colorless = 3)},
    {pass: {actor: "p1"}},
    {pass: {actor: "p2"}}
  ]
}' examples/combo-mana.json | .lake/build/bin/mtg
```

The result is `voluntary` with an `additive` certificate for three
colorless mana each round. This is **not** infinite mana in the state:
an accepted shortcut must name a finite round count. With the same
board, removing Mana Reflection leaves an exact repeat instead.

## Analyze

`{"version":5,"operation":"analyze","state":…,"actions":[…],"budget":{"automatic":100,"actions":100}}`

The runner checks a nonempty segment one action at a time. Each step
must start and end at a priority point. `automatic` bounds automatic
ticks **per action**; `actions` bounds the length of the test segment, or
the total logical actions of a bounded replay. A positive certificate can
skip more actions than the testing budget because the count is applied
arithmetically rather than by invoking the evaluator that many times.

The response has `status:"analysis"` and `analysis` with
`classification`, `reason`, `recurrence`, `decisions`, `outcome`,
`interventionPending`, `verifiedRounds`, and `rules`. The decisions name the actual holders
and original actions, rather than inferring who can interrupt from
turn parity.

| Classification | What it establishes |
| --- | --- |
| `voluntary` | The fixed segment is repeatable; one player takes the voluntary actions. No draw. |
| `mandatory` | The mandatory abilities recur if the players continue to pass. If no potential intervention remains, `outcome` is `{"type":"draw"}` under CR 104.4b and 733.4. Otherwise `interventionPending:true` leaves `outcome:null` until the players respond. |
| `bounded` | With `bounded:N`, all `N` positive repetitions were legally replayed; there is no unbounded certificate. It does not establish that `N` is maximal. |
| `notShortcuttable` | A separate decision is pending, or the detected recurrence does not meet the modeled shortcut or mandatory conditions. |
| `unknown` | The segment, its continuation, or the proof footprint did not justify a certificate. No outcome. |
| `suspended` | An automatic or test segment action budget was insufficient. No outcome. Submit the original request with a larger budget to recheck. |

For example, Devoted Druid without Vizier can complete the fixed segment
twice, but the second counter puts it into the graveyard. A third
activation fails. Supplying `bounded:2` verifies that finite sequence;
neither the first mana gain nor the error proves an infinite loop.

## Agree to or shorten a shortcut

`operation:"shortcut"` takes the same `state` and `budget` with:

```json
{
  "proposal": { "proposer": "p1", "actions": ["…same v4 actions…"], "rounds": 100 },
  "response": { "accept": { "actor": "p2" } }
}
```

The player with priority proposes the sequence and a positive finite
count. The other player must accept or shorten it. Except for an
unopposed mandatory draw, an accepted shortcut
returns `status:"taken"`, the resulting `state`, completed `rounds`, and
CR 733.2 references. A certificate fast-forwards the state; a legal
bounded shortcut without a certificate replays each round under the
budget. The output does not fabricate a per-action trace for skipped
iterations.

A player may shorten the shortcut **without** announcing the new action:

```json
{"shorten": {"actor": "p2", "round": 17, "actionIndex": 3}}
```

`round` and `actionIndex` are zero-based. The endpoint is just **before**
that proposed action and must be a priority point belonging to the
responding player. The response is `status:"interventionRequired"` with
the checkpoint `state`, original `decision`, `completedRounds`, and
`actionIndex`. To make the different choice, submit `operation:"intervene"`
with the **original** state, proposal, response, budget, and the new
v4 `action`. The engine reconstructs the checkpoint, rejects the same
action or wrong actor, and runs the alternative under v4 semantics.
`status:"intervened"` returns its state, `scenarioStatus` and events.
If it suspends during the new action, the returned v4 state can resume
with v4 `advance`.

For a certified mandatory chain with no potential intervention, both
`accept` and a valid `shorten` return `gameOver` with a draw, not a
playable state or a prompt for an impossible action. When a player
can potentially intervene, the same shortening procedure is available.
For example, if the opponent
has Seal of Cleansing, they can shorten at their pass and destroy Pariah
instead. If both players expressly decline intervention in the ongoing
chain, submit `operation:"shortcut"` with:

```json
{"declineIntervention": {"actor": "p2", "proposerDeclines": true}}
```

`actor` is the nonproposing player and `proposerDeclines:true` records the
proposer's separate explicit decision. This response only applies to a
certified mandatory chain. It returns `status:"gameOver"` and a draw
outcome, not a synthetic v4 snapshot. `accept` only agrees to the
proposal's **finite** rounds; it is not a declaration of no intervention
in later rounds. Silence or a missing response is never a decline.

The host must authenticate which player supplied the response and enforce
both declarations or the intervening choice before exposing further actions. A CLI is
stateless and cannot enforce this if a caller independently submits a
v4 snapshot. Unknown, suspended and rejected proposals do not advance
the state. Structural request errors exit 1; analysis results and
nonterminal budget/unsupported statuses exit 0.

## What the certificate proves

`Mtg.Loop.Replay` calls the actual v4 runner and checks all priority
points. A candidate end state is compared against the **entire** start
state, not a hash. Exact equality makes the deterministic segment
repeatable. For additive growth, the candidate must differ only by:

- nonnegative mana increments with at least one positive component; or
- a positive increment to the existing singleton damage mark on the
  same indestructible permanent.

The checker proves a uniform shift law before accepting an additive
candidate. At every replay step, the exact mana payment must remain
available without the extra offset, or the same marked damage amount
must be positive on an indestructible object. The M3 effect vocabulary
does not read the surplus mana or cumulative damage on that permanent;
only exact payment and supported SBA observe relevant values. v4
separates the excess from the core transition and restores it to the
same resource, clearing mana at a step boundary and never reviving a
deleted mark. The proof holds for arbitrary offsets and for all
nonnegative repeat counts; it validates the complete final state, not
just one numeric field. It does not prove arbitrary token growth,
multiple changing damage marks, or arbitrary continuous effects.

For the supported mandatory case the checked recurrence consists of
passes and mandatory trigger resolutions, with no choice or supported
board-change event inside it, and no possible activation on involved
objects. Nonparticipating actions cannot be forced to end the loop
(CR 733.5), but the engine waits when any other battlefield ability
could offer an action. This scan is conservative: it deliberately may
wait even if available mana or target legality would prevent an
activation, rather than silently ruling out later options. Stuffy
Doll/Pariah satisfies the recurrence check without erasing the Doll's
growing damage marks. Arbitrary optional or adaptive scripts,
fragmented loops with multiple voluntary actors (CR 733.3), nested or
multi-turn shortcuts, large multiplayer games, tournament policy and
other mechanics beyond v4 are outside this checker; it does not claim
to decide every loop.
