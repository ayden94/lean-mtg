import Mtg.Play.Trace

namespace Mtg.Play

def expectPriority (state : PlayState) (actor : PlayerId) : Except PlayError Bool :=
  match state.cursor with
  | .priority player passed =>
    if actor = player then .ok passed else .error .wrongPlayer
  | _ => .error .wrongCursor

def moveCard (state : PlayState) (action : MoveAction) :
    Except PlayError (PlayState × MoveEvent) := do
  let result ← (applyMove state.game action).mapError PlayError.primitiveFailure
  return ({ state with
    game := result.after
    tapped := state.tapped.filter fun id => decide (id ≠ result.event.oldId) }, result.event)

/-- Phase/step boundaries remove unspent mana, not just all-pass priority. -/
def endStep (state : PlayState) : Tick :=
  { state := { state with
      turn := state.turn.advance
      mana := PlayerMana.empty
      cursor := .beginStep }
    events := [.stepEnded state.turn.step, .manaEmptied state.mana] }

end Mtg.Play
