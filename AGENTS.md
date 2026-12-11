# lean-mtg

The roadmap is GitHub issue #1. Work on one scoped milestone at a time and
identify the official Comprehensive Rules revision and rule numbers for
implemented MTG semantics in `docs/rules-baseline.md`. M0 is an isolated
life-effect prototype; M1 models ordinary two-player card objects and verified
primitive transitions; M2 adds a restricted turn/priority/life-spell game
loop. None of these models establishes full game legality.

- Keep game transitions pure and deterministic; validate inputs at the protocol
  edge. Expose choices and random outcomes as explicit inputs.
- Keep executable rules and their proofs in Lean. Do not introduce a second
  authoritative game engine.
- Express card interactions through shared rules and typed effects. Reject
  unsupported semantics explicitly rather than silently guessing.
- No `sorry`, `admit`, new axioms or unsafe shortcuts in proofs of supported
  properties. Name and document the assumptions of every verification claim.
- Separate loop candidates, checked certificates and rule-based adjudication.
  Do not conflate a timeout or an unknown result with a game outcome.
- Validate with `lake build --wfail` and `lake exe mtg-tests` from the repository root.
  Add regression cases for new rule behavior at the owning layer.
- Start each milestone from the current `main` on a single `milestone/mN`
  branch (for example `milestone/m2`). Keep its scoped child-issue work on
  that branch rather than opening a branch per child issue.
- The maintainer authorizes committing and pushing verified, in-scope changes
  to the milestone branch. Never push directly to `main`. Open a milestone PR
  targeting `main`, link its parent and child issues, and include the actual
  build, regression and applicable proof-audit results.
- Merge only through a PR after local verification, code review and passing
  CI on the exact reviewed head. If `main` has advanced, incorporate the
  current `main` into the milestone branch and repeat verification before
  merging. After confirming the result is on `main`, update
  the roadmap and close only the completed issues. Do not include unrelated
  changes, rewrite published history, or bypass failing checks.
- Do not distribute third-party card data or claim complete rules coverage
  before the relevant roadmap criteria and licensing decisions are satisfied.
