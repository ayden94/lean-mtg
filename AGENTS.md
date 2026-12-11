# lean-mtg

The roadmap is GitHub issue #1. Work on one scoped milestone at a time and
identify the official Comprehensive Rules revision and rule numbers for
implemented MTG semantics. M0 is only an isolated feasibility prototype.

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
- Validate with `lake build` and `lake exe mtg-tests` from the repository root.
  Add regression cases for new rule behavior at the owning layer.
- Do not distribute third-party card data or claim complete rules coverage
  before the relevant roadmap criteria and licensing decisions are satisfied.
