# lean-mtg

An experimental, headless Magic: The Gathering rules engine written in Lean 4.
The long-term goal is executable rules with machine-checked correctness
properties, including interactions among all ordinary Comprehensive Rules cards.

**Status: M2 — restricted two-player turn/priority engine, not a full MTG engine.**
The version 1 life-effect prototype remains supported. Version 2 adds
ordinary face-up card snapshots, a verified cross-zone movement primitive,
recorded library shuffle outcomes, deterministic replay and baseline visibility.
Version 3 adds turn and priority progression, basic-land mana, explicit
simple life-spell casting/payment, LIFO resolution, basic life/empty-draw
state-based actions, cleanup choices, and resumable rule-linked execution.
The engine does not yet implement creatures/combat actions, damage,
triggers, replacement/continuous effects, or the full card corpus.

## Quickstart

Install the [Lean toolchain manager](https://lean-lang.org/install/).
The `lean-toolchain` file pins the compiler for this project.

From the repository root on macOS or Linux:

```sh
lake build --wfail
.lake/build/bin/mtg < examples/life-loss.json
.lake/build/bin/mtg < examples/move-card.json
.lake/build/bin/mtg < examples/play-cast.json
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
there is no Oracle card lookup yet. Unknown JSON properties are ignored. Invalid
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
- `Mtg/Protocol/`: version 2 and 3 codecs and dispatch, alongside v1.
- `Main.lean`: process boundary; reads stdin and emits the JSON response.
- `Tests.lean`, `Tests/`: state and protocol regression tests, including the
  actual CLI executable.

The proofs establish properties of this restricted model, not fidelity to the
full official rules. Future milestones will introduce richer game effects,
trigger and replacement processing, and a typed card DSL.

The first flagship milestone is proof-backed combo analysis. Loop detection is
separate from loop verification and official shortcut adjudication. An
unverified repetition or an exhausted execution budget is not proof of a draw.

## Roadmap

See the [roadmap issue](https://github.com/ayden94/lean-mtg/issues/1) and
[M2](https://github.com/ayden94/lean-mtg/issues/4). The official
[Comprehensive Rules](https://magic.wizards.com/en/rules) are the intended
normative source for future game semantics.

## License

The engine source code is licensed under the [MIT License](LICENSE).
This project is unofficial and does not currently distribute a third-party
card corpus or artwork. Future card-data distribution is tracked in
[M6](https://github.com/ayden94/lean-mtg/issues/8).
