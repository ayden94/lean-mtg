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

## M2 turn and play subset

| CR references | Owner | Verified M2 boundary |
| --- | --- | --- |
| 103.8a, 500.1–3, 501.1, 502.3–4, 503.1, 504.1–2, 505.1, 507.2, 508.1–2, 508.8, 511.1, 513.1, 514.1, 514.3 | `Mtg/Play/Turn.lean`, `Automatic.lean` | Ordinary two-player step sequence, first-turn draw skip, untap/draw, empty combat, cleanup discard; no combat actions. |
| 117.1–5, 500.2 | `Mtg/Play/Actions.lean`, `Automatic.lean` | First pass hands priority to the opponent, consecutive passes resolve one top spell or end an empty step, taking an action resets passes. |
| 305.1–3, 400.7 | `Mtg/Play/Actions.lean` and M1 move | One ordinary land play on active main with empty stack, no stack entry. |
| 106.4, 107.4a–c, 605.3a–b | `Mtg/Play/Mana.lean`, `Actions.lean`, `Common.lean` | Immediate one-mana land actions, exact colored/colorless and generic payment, empty pools at step end. |
| 601.2c, 601.2h–i, 117.1a | `Mtg/Play/Catalog.lean`, `Actions.lean` | Fixed simple life-spell profiles, target/player timing and atomic payment/commit. Pre-cast input negotiation is an API boundary, not a full casting-substep execution. |
| 608.2b–c, 608.2n, 400.7, 704.4 | `Mtg/Play/Automatic.lean` | LIFO instant/sorcery, legal player targets, all instructions then owner graveyard; no SBA interleaved. |
| 117.5, 704.3, 704.5a–b, 104.4a | `Mtg/Play/Turn.lean`, `Automatic.lean` | Check supported life/empty-draw losses before priority, including simultaneous two-player loss. |
| 504.1, 704.5b; 122.1d (unsupported) | `Mtg/Play/State.lean` | Reject draw-failure markers inconsistent with the pending/terminal empty-draw state; reject all counters in v3 rather than ignoring counter effects. |
| 514.1, 404.3 | `Mtg/Play/Actions.lean`, `Automatic.lean` | Explicit discard choice to seven cards with chosen order, no priority during ordinary cleanup. |

`Mtg/Proofs/Play.lean` proves the first-turn skip and cleanup turn change,
the three consecutive-pass outcomes, simultaneous loss and no loss,
the SBA priority boundary, exact mana cost and payment conservation, and
zero-fuel nonterminal suspension. M1 moves still construct their structural
preservation proofs. The extended `PlayState.WellFormed` invariant is
checked at the v3 input and each candidate-transition boundary; this is
checked partial correctness, not a theorem that every MTG action is
modeled or every valid snapshot is reachable. `Tests/PlayTurn.lean`,
`Tests/PlayStack.lean` and `Tests/PlayProtocol.lean` cover the above groups.

The 14 selected M2 theorem dependency checks (`#print axioms`) reported
only standard `propext`, `Quot.sound`, and `Classical.choice`
(the zero-fuel declarations use the latter). The exact-payment
projection has no axiom dependency. No project-specific or admitted
axioms were reported.

## M3 combo-capable effects

| CR references | Owner | Supported boundary |
| --- | --- | --- |
| 302.6, 106.12, 118.11, 602.2a–b, 605.1a, 605.3b | `Mtg/Combo/Stack.lean` | Current source/target and exact activation costs; nonmana stack placement precedes automatic cost events; no response in the middle of a cost or mana ability. |
| 614.5–6, 615.1, 616.1e–f, 120.4 | `Mtg/Combo/Events.lean` | Fixed local replacement/prevention patterns; explicit affected-player choice, re-evaluate applicability and do not reapply the same rule to one proposal. |
| 119, 120.3, 122, 111, 400.7, 701.7–8, 701.21, 701.26 | `Mtg/Combo/Primitive.lean` | Typed life, damage, counters, tokens, movement, sacrifice and tap/untap; M1 proof-producing move reused. |
| 101.4, 113.7a, 400.7e, 603.2–3, 603.6c, 608.2b–d, 608.2h | `Mtg/Combo/Events.lean`, `Stack.lean` | Register from committed events, retain last-known counters and exact first graveyard object for own-death triggers, APNAP ordering and LIFO resolution with targets and choices. |
| 117.5, 303.4c, 404.3, 702.12b, 704.3–5 | `Mtg/Combo/Sba.lean` | Repeated supported SBA batches, then triggers and priority. Multiple same-owner simultaneous graveyard moves are rejected rather than guessing order. |
| 106.4, 117.4, 500.2 | `Mtg/Combo/Stack.lean` | When both players pass on the empty stack, stop at the end of this scenario step and empty mana. |

`Mtg.Combo.advance_zero` and `Mtg.Combo.continue_add` prove the zero-fuel
snapshot identity and equivalence of split and uninterrupted automatic
budgets, including the concatenated trace and errors. These are not
reachability, full rules fidelity, or loop termination theorems. See
[protocol v4](protocol-v4.md) for scenario setup, supported mechanics,
state trust and official card references.

## M4 repeat certificates and shortcuts

| CR references | Owner | Supported boundary |
| --- | --- | --- |
| 733.1b, 733.2a | `Mtg/Loop/Replay.lean`, `Certificate.lean`, `Growth.lean` | Nonempty fixed priority-to-priority segments replay on v4; compare the full state or prove a uniform resource shift before accelerating. |
| 733.2b–c | `Mtg/Loop/Shortcut.lean` | Other player explicitly agrees or names their earlier priority point; a shortened endpoint requires a different legal action. |
| 104.4b, 733.4–5 | `Mtg/Loop/Shortcut.lean` | A certified mandatory trigger chain draws only without potential intervention or after both players explicitly decline. Legal shortening remains available; no player is made to activate an uninvolved object. Never draw from exhaustion or a candidate. |
| 733.1c, 733.3, 733.6 | `Mtg/Loop/Shortcut.lean` | Tournament policy, arbitrary fragmented recurrence and conditional alternatives are not adjudicated; use a conservative result outside the checker. |

`exact_repetition`, `growing_repetition`, `growing_from_start` and
`certified_jump` prove state equivalence with iterative v4 replay.
`act_addManaReserve` and `act_addMarkReserve` give the per-step resource
commutation laws; `draw_needs_mandatory_certificate` separates adjudication
from observation. See [protocol v5](protocol-v5.md) for the precise
priority, resource and decision assumptions.

## M5 expanded combat mechanics

| CR references | Owner | Verified boundary |
| --- | --- | --- |
| 506.4, 508.1, 509.1, 510.1–4, 702.2–4/7/9/10/12/15/17/19/20/111 | `Mtg/Mechanics/Combat.lean`, `Battle.lean` | Player defenders, supported attack/block keywords, persistent blocked status, per-seat assignments, single damage batch, first/double strike, lifelink, deathtouch and trample. No planeswalker/battle targets, bands, combat taxes, general restrictions, requirements or damage replacements. |
| 611–613, 707.2 | `Mtg/Mechanics/Layers.lean`, `Battle.lean` | Typed copy and face-down projection; fixed supported selectors/operations, separate copiable values, layer-before-timestamp order, reevaluated dependencies, cycle fallback and cross-layer target persistence. No arbitrary characteristic-defining expressions, rule creation, merged permanents or general dependency inference. |
| 612.1–4, 603.6c, 603.10a, 704.3/5 | `Mtg/Mechanics/Layers.lean`, `Battle.lean`, `Scenario.lean` | Typed subtype edits reach death-trigger matching and the token descriptor. Use evaluated pre-death characteristics, including simultaneously dying sources, then collect triggers before priority. Creature deaths in the combat model are traced; it does not expose full graveyard interactions. |
| 116, 701.27, 707.2, 708.2/5/7/8, 712.7/12/15 | `Mtg/Mechanics/Faces.lean`, `Scenario.lean`, `Mtg/Protocol/MechanicsRequest.lean` | Same-object transform, explicit paid turn-up and concealed public characteristics, including copying the face-down value. No deck-level MDFC casting, special face-down exile, or automatic reveal of hidden cards when leaving. |
| 118.9, 601.2b/f/h/i, 608.2b/c/n | `Mtg/Mechanics/Casting.lean`, `Scenario.lean` | One alternative or normal mana cost, additional costs, fixed increases/reductions/minimum and atomic exact payment. One-target combat instants with typed effects; no general spell/turn legality, nonmana costs, variable costs or mana abilities in v6. |
| 101.4, 104.1/3a, 117.3d/4, 603.3b, 800.4, 802 | `Mtg/Mechanics/Seats.lean`, `Battle.lean`, `Scenario.lean` | Rotating roster priority and APNAP, leaving during combat, combat against distinct defenders, terminal remaining-player outcome. Ordinary individual seats only; no teams, complete resource transitions or all player-departure exceptions. |

Tests in `Tests/Combat.lean`, `Tests/Layers.lean`, `Tests/Faces.lean` and
`Tests/MechanicInputs.lean` cover the scoped transition and CLI paths.
`FacedObject.transform_preservesObject` and `LockedCost.pay_requiresExact`
establish object-ID preservation and the exact-payment admission
condition, not the completeness of face or casting rules. The
Turing-machine paper component in `Tests/Combat.lean` runs the actual
typed subtype edit, toughness death, trigger and replacement-token path;
it is not a replay of the published full construction.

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
