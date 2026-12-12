# lean-mtg

An experimental, headless Magic: The Gathering rules engine written in Lean 4.
The long-term goal is executable rules with machine-checked correctness
properties, including interactions among all ordinary Comprehensive Rules cards.

**Status: M6 — versioned card coverage and validation in scoped scenarios, not a full MTG engine.**
The version 1 life-effect prototype remains supported. Version 2 adds
ordinary face-up card snapshots, a verified cross-zone movement primitive,
recorded library shuffle outcomes, deterministic replay and baseline visibility.
Version 3 adds turn and priority progression, basic-land mana, explicit
simple life-spell casting/payment, LIFO resolution, basic life/empty-draw
state-based actions, cleanup choices, and resumable rule-linked execution.
Version 4 adds a typed ability/effect program, local replacement and
prevention, trigger ordering and basic creature SBAs in midstep combo
scenarios. Version 5 checks exact and supported growing repetitions,
proves equivalence of the resulting shortcut state to bounded replay,
and separates voluntary shortcuts from verified mandatory draws.
Version 6 adds checked combat, evaluated characteristics, more than two
seats, and a limited set of combat spells and face changes. It does not
implement a full game or include a general card corpus.

## Quickstart

Install the [Lean toolchain manager](https://lean-lang.org/install/).
The `lean-toolchain` file pins the compiler for this project.

From the repository root on macOS or Linux:

```sh
lake build --wfail
.lake/build/bin/mtg < examples/life-loss.json
.lake/build/bin/mtg < examples/move-card.json
.lake/build/bin/mtg < examples/play-cast.json
.lake/build/bin/mtg < examples/combo-mana.json
lake exe mtg-tests
```

The version 1 example passes a game-state fragment, an inline typed card definition, and a
selected player to the engine. The executable reads one UTF-8 JSON request from
standard input until EOF.

```json
{
  "version": 1,
  "state": { "playerOneLife": 20, "playerTwoLife": 20 },
  "card": {
    "id": "demo-life-loss",
    "effect": { "kind": "loseLife", "amount": 3 }
  },
  "target": "p2"
}
```

Successful response (formatted for readability):

```json
{
  "version": 1,
  "status": "success",
  "state": { "playerOneLife": 20, "playerTwoLife": 17 },
  "event": {
    "kind": "loseLife",
    "cardId": "demo-life-loss",
    "target": "p2",
    "amount": 3
  }
}
```

The other supported effect is `gainLife`. Both effects require a nonnegative
integer amount; life totals are signed integers. Valid player identifiers are
`p1` and `p2`. The card identifier must be nonempty, but is only descriptive:
this v1 operation does not look up Oracle identities. Unknown JSON properties are ignored. Invalid
JSON or unsupported requests produce a JSON response with `status: "error"`,
an error code (`invalid_json` or `invalid_request`), a message, and exit code `1`.
Successful requests exit with code `0`.

## M1 state transition API

Version 2 accepts a complete snapshot of the supported two-player model and
either a `step`, `replay` or `view` request. In the
[move-card example](examples/move-card.json), a creature controlled by p1
but owned by p2 moves from the battlefield into p2's graveyard.
The move preserves physical card ID `104`, replaces current object ID `4`
with `8`, removes its counters, and increments the allocator to `9`.
An old object ID cannot be reused to address the moved card.

See the [version 2 protocol](docs/protocol-v2.md) for the complete request and
response contract and [rule baseline](docs/rules-baseline.md) for the pinned
Comprehensive Rules edition and verified scope. The snapshot and event log
are trusted engine data; do not expose them to players as-is.

## M2 game progression API

Version 3 accepts a trusted extended game snapshot and an `act` or
`advance` request with a budget for automatic ticks. The
[play-cast example](examples/play-cast.json) first requests a target/payment
choice for a demonstration spell. Committing the choice puts a fresh object
on the stack. After two consecutive passes, the spell resolves; the next
automatic tick checks state-based losses before granting priority.

The response can require player input, request a pending choice, indicate
game over, or suspend at an automatic cursor. Suspension is resumable, not
a draw or other game outcome. See the [version 3 protocol](docs/protocol-v3.md)
for the complete contract and limitations.

## M3 combo scenario API

[Version 4](docs/protocol-v4.md) runs midstep ability and effect
scenarios through typed events, replacements, choices, triggers and
state-based actions. The mana example suspends after accepting the
activation; resuming applies Mana Reflection and leaves the controller
with six colorless mana. An ability source is resolved by its current
object identity, not by a special-case card-pair rule.

## M4 loop analysis API

[Version 5](docs/protocol-v5.md) replays a proposed segment against
the v4 engine. It can certify that Basalt Monolith returns to the same
state, or adds three colorless mana per round with Mana Reflection.
The other player can shorten a voluntary shortcut at their priority
point and make a different choice. Only a confirmed mandatory chain,
such as the supported Stuffy Doll/Pariah scenario, yields a loop draw,
and only when neither player can intervene or both explicitly decline.

## M5 mechanics scenario API

[Version 6](docs/protocol-v6.md) executes combat from a checked scenario
recipe. It models attack and block declarations, per-seat damage
assignments, simultaneous damage, scoped characteristic layers, and
APNAP trigger ordering. It can replay a player leaving combat at priority,
or an explicit alternate-cost spell changing a creature before damage.
See [M5 scope](docs/m5-scope.md) for the mechanics the replay does not cover.

## M6 versioned catalog API

[Version 7](docs/protocol-v7.md) looks up original typed card definitions at a
pinned catalog revision and reports per-ability status. It does not guess at
missing or unsupported semantics. The [scope and coverage](docs/m6-scope.md)
and [independent validation](docs/m6-validation.md) distinguish the inventory
target from the small set of executable profiles and tested interactions.

## Architecture

```text
JSON request → typed card definition + state + selected player
             → pure Lean transition → new state + event → JSON
                       │
                       └── machine-checked properties
```

- `Mtg/Life.lean`: isolated state model and executable life effects.
- `Mtg/Protocol.lean`: JSON parsing, validation, and response encoding.
- `Mtg/Proofs/Life.lean`: two theorems for every state, player and life effect:
  the other player's life is preserved, and the chosen player's life changes
  according to the effect.
- `Mtg/Model/`: typed card and object identities, zones, structural state
  validity and baseline views.
- `Mtg/Rules/`, `Mtg/Proofs/`: relational and executable ordinary moves,
  recorded shuffles, replay and preservation theorems.
- `Mtg/Play/`: typed turn and priority cursors, mana, card profiles,
  explicit actions, automatic ticks and the bounded execution engine.
- `Mtg/Combo/`: typed v4 programs, event pipelines, stack and resumable
  priority, with proof-producing M1 zone moves and M2 mana/priority primitives.
- `Mtg/Loop/`: v5 deterministic replay, exact/additive certificates,
  state-equivalent acceleration and scoped shortcut adjudication.
- `Mtg/Mechanics/`: scoped expanded characteristics, combat, casts, face
  changes, seating and deterministic priority.
- `Mtg/Corpus.lean`: versioned card definitions and checked profile lookup.
- `Mtg/Protocol/`: version 2–7 codecs and dispatch, alongside v1.
- `Main.lean`: process boundary; reads stdin and emits the JSON response.
- `Tests.lean`, `Tests/`: state and protocol regression tests, including the
  actual CLI executable.

The proofs establish properties of this restricted model, not fidelity to the
full official rules. Future milestones will broaden the supported
mechanics and validate coverage on a larger card set.

The first flagship milestone is proof-backed combo analysis. Loop detection is
separate from loop verification and official shortcut adjudication. An
unverified repetition or an exhausted execution budget is not proof of a draw.

## Roadmap

See the [roadmap issue](https://github.com/ayden94/lean-mtg/issues/1) and
[M6](https://github.com/ayden94/lean-mtg/issues/8). The official
[Comprehensive Rules](https://magic.wizards.com/en/rules) are the intended
normative source for future game semantics.

## License

The engine source code is licensed under the [MIT License](LICENSE).
This project is unofficial and does not distribute a third-party card corpus
or artwork. See the [M6 distribution boundary](docs/m6-scope.md#distribution-boundary).
