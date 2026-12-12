# M5 implementation and verification scope

Tracking: #7 and its child issues #28–31. This is an implementation
checklist, not a coverage claim.
Use the November 6, 2026 Comprehensive Rules baseline in
[rules-baseline.md](rules-baseline.md).

## Execution boundary

Preserve versions 1–5, including the v4 state/transition interface used by
the v5 recurrence proofs. The expanded runtime needs named seats, a combat
cursor, and evaluated rather than merely printed characteristics. Expose
these in a new version; do not widen a v4 snapshot silently or make a v5
certificate speak for the new runtime. Share rules and primitives where
their inputs and invariants match. Implement rules in Lean, not in the
protocol or in a second reference implementation.

## Acceptance ledger

| Work | Required evidence |
| --- | --- |
| Combat (CR 506–511, 702) | Explicit attacker, blocker and damage choices; validate restrictions, assignment and strike steps; retain blocked status when blockers leave; apply simultaneous damage before SBA and triggers. Cover both empty and populated combat. |
| Continuous characteristics (CR 611–613) | Recompute from base values, apply layers/sublayers, timestamp and dependency ordering, including cycles and effects that apply in multiple layers. Regression must distinguish a true dependency from two effects that only touch the same field. |
| Copy and text (CR 612, 707) | Preserve copiable values separately from final characteristics. Exercise text changes in typed semantics, not just the rendered description, and verify what is and is not copied. |
| Face state (CR 708, 712) | Distinguish public characteristics from private identity, including face-down copy and turning up. Distinguish transform from a move; test which face is active in different zones and which identity a player may see. |
| Alternate costs (CR 118.9, 601.2) | Choose one source of alternative cost, separate additional costs, freeze the total before payment and reject unfunded or ineligible casting attempts without partial state changes. |
| Multiplayer (CR 101.4, 117, 800, 802) | Roster-driven APNAP and priority, explicit defenders, player departure and remaining-player outcome; include a three-player scenario with departure before play proceeds. |
| Other normal mechanics and typed extensions | Enumerate capabilities and unsupported cases instead of using catch-all card text or guessed behaviors. A typed extension must use the same checked transitions, explicit choices, and trace path as ordinary rules. |
| Coverage and compatibility | Map new behavior to exact rule references, executable tests and known omissions. Preserve the v1–v5 suites and do not infer full rules coverage from the fixtures. |

## Published expressiveness regression

Churchill, Biderman and Herrick, [*Magic: The Gathering is Turing
Complete*, arXiv:1904.09828v2](https://arxiv.org/abs/1904.09828v2),
section IV, encodes the tape symbol in creature type, direction in color,
distance in toughness, and machine state in the phased trigger bank.
One useful executable slice is a death selected by a toughness change,
followed by a type-sensitive trigger that creates a token representing
the replacement symbol/direction. The full construction additionally
needs control-changing attachments, color-based damage replacement and
counters, library-bottom replacement, forced alternate-cost casting,
phasing and upkeep/draw interactions, and explicit win conditions.
Track each missing capability separately. Do not use a hard-coded Turing
transition, call a component test a reproduction of the full construction,
or infer a draw when the engine merely exhausts a replay budget.
