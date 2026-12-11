import Mtg.Play.Common

namespace Mtg.Play

private def controlledBy (state : PlayState) (player : PlayerId) (id : ObjectId) : Bool :=
  match state.game.findObject id with
  | some object => decide (object.controller = some player)
  | none => false

private def beginUntap (state : PlayState) : Tick :=
  let controlled := controlledBy state state.turn.active
  let untapped := state.tapped.filter controlled
  let next := endStep { state with tapped := state.tapped.filter (fun id => !controlled id) }
  { next with events := .untapped untapped :: next.events }

private def beginDraw (state : PlayState) : Except PlayError Tick := do
  let active := state.turn.active
  match (state.game.objectsIn (.library active)).head? with
  | none =>
    return ⟨{ state with
      failedDraw := some active
      cursor := .checkSba active false }, [.drawFailed active]⟩
  | some card =>
    let (moved, event) ← moveCard state ⟨card.id, .hand active, .top, none⟩
    return ⟨{ moved with cursor := .checkSba active false }, [.drewCard active event]⟩

private def beginCleanup (state : PlayState) : Tick :=
  let count := state.excessHand
  if count = 0 then ⟨{ state with cursor := .finishCleanup }, []⟩
  else ⟨{ state with cursor := .chooseDiscard state.turn.active count },
    [.discardRequested state.turn.active count]⟩

def beginStep (state : PlayState) : Except PlayError Tick := do
  let next ← match state.turn.step with
    | .untap => pure (beginUntap state)
    | .draw => beginDraw state
    | .cleanup => pure (beginCleanup state)
    | _ => pure ⟨{ state with cursor := .checkSba state.turn.active false }, []⟩
  return { next with events := .stepBegan state.turn.number state.turn.step :: next.events }

private def resolveInstructions (controller : PlayerId) (target : Option PlayerId)
    (life : LifeState) : List LifeInstruction → Except PlayError (LifeState × List TraceEvent)
  | [] => .ok (life, [])
  | instruction :: rest => do
    let recipient ← match instruction.recipient with
      | .controller => pure controller
      | .target => match target with
        | some player => pure player
        | none => throw .invalidTransition
    let changed := applyLifeEffect life recipient instruction.effect
    let (finalLife, events) ← resolveInstructions controller target changed rest
    return (finalLife, .lifeChanged recipient instruction.effect :: events)

/-- Resolve precisely the top spell, all its instructions, then its zone
move. SBA is a separate automatic tick, never interleaved with instructions. -/
def resolveTop (state : PlayState) : Except PlayError Tick := do
  let entry :: rest := state.stack | throw .invalidTransition
  let some (object, .lifeSpell spell) := state.objectProfile entry.object | throw .invalidTransition
  let some controller := object.controller | throw .invalidTransition
  unless spell.target.accepts controller entry.target do throw .invalidTransition
  let (life, effects) ← resolveInstructions controller entry.target state.game.life spell.instructions
  let changed := { state with game := { state.game with life := life } }
  let (moved, event) ← moveCard changed ⟨entry.object, .graveyard object.card.owner, .top, none⟩
  return {
    state := { moved with
      stack := rest
      cursor := .checkSba state.turn.active false }
    events := effects ++ [.spellResolved event] }

def checkSba (state : PlayState) (player : PlayerId) (passed : Bool) : Tick :=
  match state.outcome with
  | some result =>
    ⟨{ state with cursor := .gameOver result }, [.sbaChecked (some result), .gameEnded result]⟩
  | none => ⟨{ state with cursor := .priority player passed },
    [.sbaChecked none, .priorityGranted player passed]⟩

private def finishCleanup (state : PlayState) : Tick :=
  match state.outcome with
  | some result =>
    ⟨{ state with cursor := .gameOver result }, [.sbaChecked (some result), .gameEnded result]⟩
  | none =>
    let next := endStep state
    { next with events := .sbaChecked none :: next.events }

def automaticTick (state : PlayState) : Except PlayError Tick :=
  match state.cursor with
  | .beginStep => beginStep state
  | .checkSba player passed => .ok (checkSba state player passed)
  | .resolveTop => resolveTop state
  | .finishCleanup => .ok (finishCleanup state)
  | _ => .error .wrongCursor

end Mtg.Play
