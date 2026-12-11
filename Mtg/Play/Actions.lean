import Mtg.Play.Common

namespace Mtg.Play

def playLand (state : PlayState) (actor : PlayerId) (source : ObjectId) :
    Except PlayError Tick := do
  let _ ← expectPriority state actor
  unless state.sorceryTiming actor && !state.turn.landPlayed do
    throw .illegalLand
  let some (object, profile) := state.objectProfile source | throw .objectNotFound
  let .basicLand _ := profile | throw .illegalLand
  unless object.zone = .hand actor do
    throw .illegalLand
  let (moved, event) ← moveCard state ⟨source, .battlefield, .top, some actor⟩
  return {
    state := { moved with
      turn := { moved.turn with landPlayed := true }
      cursor := .checkSba actor false }
    events := [.landPlayed actor event] }

private def manaCursor (state : PlayState) (actor : PlayerId) : Except PlayError Cursor :=
  match state.cursor with
  | .priority holder _ =>
    if actor = holder then .ok (.checkSba actor false) else .error .wrongPlayer
  | .chooseCast holder source _ =>
    if actor = holder then .ok (.chooseCast holder source false) else .error .wrongPlayer
  | _ => .error .wrongCursor

def activateMana (state : PlayState) (actor : PlayerId) (source : ObjectId) :
    Except PlayError Tick := do
  let cursor ← manaCursor state actor
  let some (object, profile) := state.objectProfile source | throw .objectNotFound
  let .basicLand kind := profile | throw .illegalMana
  unless object.zone = .battlefield ∧ object.controller = some actor ∧ source ∉ state.tapped do
    throw .illegalMana
  return {
    state := { state with
      mana := state.mana.set actor ((state.mana.get actor).addOne kind)
      tapped := source :: state.tapped
      cursor := cursor }
    events := [.manaAdded actor source kind] }

/-- This is a pre-cast input negotiation: no spell is on the stack until a
complete legal target and payment have been provided. -/
def requestCast (state : PlayState) (actor : PlayerId) (source : ObjectId) :
    Except PlayError Tick := do
  let passed ← expectPriority state actor
  unless (state.spellToCast actor source).isSome do
    if (state.game.findObject source).isNone then throw .objectNotFound
    else throw .illegalCast
  return {
    state := { state with cursor := .chooseCast actor source passed }
    events := [.castChoiceRequested actor source] }

def commitCast (state : PlayState) (actor : PlayerId) (target : Option PlayerId)
    (payment : ManaPool) : Except PlayError Tick := do
  let .chooseCast holder source _ := state.cursor | throw .wrongCursor
  unless actor = holder do throw .wrongPlayer
  let some (_, spell) := state.spellToCast actor source | throw .illegalCast
  unless spell.target.accepts actor target do throw .illegalTarget
  let pool := state.mana.get actor
  unless spell.cost.Accepts pool payment do throw .illegalPayment
  let (moved, event) ← moveCard state ⟨source, .stack, .top, some actor⟩
  return {
    state := { moved with
      mana := moved.mana.set actor (pool.subtract payment)
      stack := ⟨event.newId, target⟩ :: moved.stack
      cursor := .checkSba actor false }
    events := [.spellCast actor event target payment] }

def cancelCast (state : PlayState) (actor : PlayerId) : Except PlayError Tick := do
  let .chooseCast holder _ passed := state.cursor | throw .wrongCursor
  unless actor = holder do throw .wrongPlayer
  return {
    state := { state with cursor := .checkSba actor passed }
    events := [.castChoiceCancelled actor] }

private def discardMany (state : PlayState) (actor : PlayerId) :
    List ObjectId → Except PlayError Tick
  | [] => .ok ⟨state, []⟩
  | id :: rest => do
    let (moved, event) ← moveCard state ⟨id, .graveyard actor, .top, none⟩
    let result ← discardMany moved actor rest
    return ⟨result.state, .discarded actor event :: result.events⟩

def discardForCleanup (state : PlayState) (actor : PlayerId) (cards : List ObjectId) :
    Except PlayError Tick := do
  let .chooseDiscard holder count := state.cursor | throw .wrongCursor
  unless actor = holder do throw .wrongPlayer
  unless cards.length = count ∧ cards.Nodup do throw .invalidDiscard
  unless cards.all (fun id =>
      match state.game.findObject id with
      | some object => decide (object.zone = .hand actor)
      | none => false) do throw .invalidDiscard
  let discarded ← discardMany state actor cards
  return { discarded with state := { discarded.state with cursor := .finishCleanup } }

def passPriority (state : PlayState) (actor : PlayerId) : Except PlayError Tick := do
  let passed ← expectPriority state actor
  match decidePass actor passed state.stack.isEmpty with
  | .handOff next =>
    return ⟨{ state with cursor := .checkSba next true }, [.priorityPassed actor]⟩
  | .resolve =>
    return ⟨{ state with cursor := .resolveTop }, [.priorityPassed actor]⟩
  | .advance =>
    let next := endStep state
    return { next with events := .priorityPassed actor :: next.events }

end Mtg.Play
