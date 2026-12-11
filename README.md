# lean-mtg

An experimental, headless Magic: The Gathering rules engine written in Lean 4.
The long-term goal is executable rules with machine-checked correctness
properties, including interactions among all ordinary Comprehensive Rules cards.

**Status: M1 — ordinary-card state model, not a playable MTG engine.**
The version 1 life-effect prototype remains supported. Version 2 adds
ordinary face-up card snapshots, a verified cross-zone movement primitive,
recorded library shuffle outcomes, deterministic replay and baseline visibility.
The engine does not yet implement full turns, casting, costs, damage, target
legality, replacement effects, state-based actions, or game outcomes.

## Quickstart

Install the [Lean toolchain manager](https://lean-lang.org/install/).
The `lean-toolchain` file pins the compiler for this project.

From the repository root on macOS or Linux:

```sh
lake build
.lake/build/bin/mtg < examples/life-loss.json
.lake/build/bin/mtg < examples/move-card.json
lake exe mtg-tests
```

The example passes a game-state fragment, an inline typed card definition, and a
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
- `Mtg/Protocol/`: version 2 codecs and dispatch, alongside the v1 protocol.
- `Main.lean`: process boundary; reads stdin and emits the JSON response.
- `Tests.lean`, `Tests/`: state and protocol regression tests, including the
  actual CLI executable.

The proofs establish properties of this restricted model, not fidelity to the
full official rules. Future milestones will introduce turn progression,
priority, stack resolution, replacement effects and a typed card DSL.

The first flagship milestone is proof-backed combo analysis. Loop detection is
separate from loop verification and official shortcut adjudication. An
unverified repetition or an exhausted execution budget is not proof of a draw.

## Roadmap

See the [roadmap issue](https://github.com/ayden94/lean-mtg/issues/1) and
[M1](https://github.com/ayden94/lean-mtg/issues/3). The official
[Comprehensive Rules](https://magic.wizards.com/en/rules) are the intended
normative source for future game semantics.

## License

The engine source code is licensed under the [MIT License](LICENSE).
This project is unofficial and does not currently distribute a third-party
card corpus or artwork. Future card-data distribution is tracked in
[M6](https://github.com/ayden94/lean-mtg/issues/8).
