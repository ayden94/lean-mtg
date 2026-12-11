# Rule baseline: 2026-11-06

Reference: [Magic Comprehensive Rules, 2026-11-06 revision](https://media.wizards.com/2026/downloads/MagicCompRules%2020261106.txt).
The engine and its tests refer to this exact edition, rather than a moving
latest version. An edition update requires reviewing rule number and semantic
changes. This repository does not bundle the rulebook or an Oracle card corpus.

## Traceability

Each implemented rule identifies its rule number, the module owning the
behavior and the exact supported boundary. `partial` never implies all
subrules are implemented. A proof about the model is not proof of fidelity
to every rule or exception in the rulebook.

| CR references | Owner | M1 boundary | Evidence |
| --- | --- | --- | --- |
| 108.3, 108.4, 109.1, 109.4 | `Mtg/Model/State.lean`, `Mtg/Model/Validity.lean` | Ordinary physical cards and distinct current objects; persistent owner, controller only on stack/battlefield. | `testValidity`, `testMove`. |
| 109.3 | `Mtg/Model/State.lean` | Ordinary-card base characteristic descriptors and opaque text/ability references; no dynamic evaluation or special-format hand/life modifiers. | Snapshot round-trip and CLI `testExample`. |
| 122.1 | `Mtg/Model/Validity.lean` | Positive quantities of distinct counter kinds. | `testValidity`. |
| 400.1, 400.3 | `Mtg/Model/State.lean`, `Mtg/Model/Validity.lean` | Seven ordinary zones; a card can occupy its owner's hand, library or graveyard only. The primitive requires an already normalized destination; automatic redirection by CR 400.3 is not yet implemented. Optional ante and special/non-card objects excluded. | `testValidity`, `testMove`, `afterMove_wellFormed`. |
| 400.2, 401.2–3, 402.3 | `Mtg/Model/Visibility.lean` | Baseline library secrecy and owner-only hands, public counts, ordinary face-up public zones; no special look/reveal or remembered knowledge. | `viewFor_visibleOnly`, `testVisibility`, `testWireView`. |
| 401.2, 404.2, 405.2 | `Mtg/Model/State.lean` | A list filtered by zone represents that zone's order, top first. | `testMove`, `ShuffleSpec.preservesOtherZone`. |
| 400.7, 122.2 | `Mtg/Rules/Move.lean`, `Mtg/Proofs/Move.lean` | A cross-zone move creates a fresh object and resets counters; exceptions and detailed entry/leave effects remain out of scope. | `MoveSpec` freshness, removal, card preservation, counter reset, `testMove`. |
| 701.24a, 701.24e | `Mtg/Rules/Shuffle.lean`, `Mtg/Proofs/Shuffle.lean` | Accept a recorded external shuffle order, including an empty/single-card library. Random sampling and trigger processing are not yet modeled. | `ShuffleSpec` permutation and order theorems, `testShuffleAndReplay`. |

The named regression groups are in `Tests/Model.lean` and
`Tests/StateProtocol.lean`; `lake exe mtg-tests` executes both.

## Model scope

`GameState.WellFormed` expresses structural validity of a two-player snapshot,
not reachability from a real game or the legality of a requested spell.
Each current object ID and physical card ID is unique, and current object IDs
must be below the next allocator value. Prior identities are not stored in a
snapshot; monotonic allocation is enforced across transitions.

`Extracts`, `MoveSpec`, `ShuffleSpec`, and `StepSpec` are relational
specifications. Executable `step` returns a result carrying a proof of
`StepSpec` on success. The `afterMove_wellFormed` theorem establishes
structural validity from the initial snapshot and the supported move
conditions; the engine does not need to re-validate a move's output.
`MoveSpec` theorems also establish freshness, removal of the old identity,
physical-card preservation, counter reset and allocator advancement.
`ShuffleSpec` theorems establish a permutation of the original objects,
validity, the exact requested order and unchanged order in every other zone.
`GameState.viewFor_visibleOnly` verifies the baseline visibility predicate
for every visible description. These are partial correctness guarantees;
they do not establish completeness of all legal MTG actions or rule exceptions.

The M1 proof dependency audit (`#print axioms`) uses Lean's standard
`propext` and `Quot.sound`; the two shuffle order theorems also use
`Classical.choice`. The audited proofs have no added project axioms or
admitted obligations.

The game object's base card descriptor is stable across ordinary zone changes,
but a persistent physical card ID is **not** an actionable game object ID.
The trusted engine may know both; the baseline player view omits physical IDs,
library card identities/order, and the opponent's hand identities.

M1 excludes tokens, spell copies, abilities on the stack, merged or face-down
objects, characteristic-defining abilities, alternative cards/faces, outside-
game operations, comprehensive turn/casting legality, replacement effects,
and all special zone-change exceptions. Later milestones expand the semantic
object model rather than pretending unsupported rules are ordinary moves.
