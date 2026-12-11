import Mtg.Play.Turn
import Mtg.Play.Catalog
import Mtg.Rules.Move

namespace Mtg.Play

structure StackEntry where
  object : ObjectId
  target : Option PlayerId
deriving DecidableEq, Repr

structure PlayState where
  game : GameState
  turn : Turn
  cursor : Cursor
  catalog : List CatalogEntry
  mana : PlayerMana := PlayerMana.empty
  tapped : List ObjectId := []
  stack : List StackEntry := []
  failedDraw : Option PlayerId := none
deriving DecidableEq, Repr

def PlayState.profileFor (state : PlayState) (definitionId : String) : Option CardProfile :=
  (state.catalog.find? fun entry => entry.definitionId == definitionId).map CatalogEntry.profile

def PlayState.objectProfile (state : PlayState) (id : ObjectId) :
    Option (GameObject × CardProfile) := do
  let object ← state.game.findObject id
  let profile ← state.profileFor object.card.definitionId
  return (object, profile)

def PlayState.sorceryTiming (state : PlayState) (player : PlayerId) : Bool :=
  decide (state.turn.active = player) && state.turn.step.isMain && state.stack.isEmpty

def PlayState.spellToCast (state : PlayState) (player : PlayerId) (id : ObjectId) :
    Option (GameObject × LifeSpell) := do
  let (object, profile) ← state.objectProfile id
  match profile with
  | .basicLand _ => none
  | .lifeSpell spell =>
    if object.zone = .hand player ∧
        (spell.speed = .instant ∨ state.sorceryTiming player = true) then
      some (object, spell)
    else none

def PlayState.excessHand (state : PlayState) : Nat :=
  (state.game.objectsIn (.hand state.turn.active)).length - 7

def PlayState.outcome (state : PlayState) : Option Outcome :=
  lossOutcome state.game.life state.failedDraw

private def validObject (state : PlayState) (object : GameObject) : Bool :=
  object.counters.isEmpty && (match state.profileFor object.card.definitionId with
  | none => false
  | some profile => profile.matchesObject object)

private def validTapped (state : PlayState) (id : ObjectId) : Bool :=
  match state.game.findObject id with
  | some object => decide (object.zone = .battlefield)
  | none => false

private def validStackEntry (state : PlayState) (entry : StackEntry) : Bool :=
  match state.objectProfile entry.object with
  | some (object, .lifeSpell spell) =>
    match object.controller with
    | some player => decide (object.zone = .stack) && spell.target.accepts player entry.target
    | none => false
  | _ => false

private def validFailedDraw (state : PlayState) : Bool :=
  match state.failedDraw with
  | none => true
  | some player =>
    decide (player = state.turn.active ∧ state.turn.step = .draw) &&
    (state.game.objectsIn (.library player)).isEmpty &&
    state.stack.isEmpty && decide (state.mana = PlayerMana.empty) &&
    (match state.cursor with
      | .checkSba holder passed => decide (holder = player) && !passed
      | .gameOver outcome => decide (state.outcome = some outcome)
      | _ => false)

private def validCursor (state : PlayState) : Bool :=
  let live := decide (state.outcome = none)
  let priorityStep := state.turn.step.hasPriority
  let noStack := state.stack.isEmpty
  let cleanup := decide (state.turn.step = .cleanup) && noStack &&
    decide (state.mana = PlayerMana.empty)
  match state.cursor with
  | .beginStep => noStack && live && decide (state.mana = PlayerMana.empty)
  | .checkSba _ _ => priorityStep
  | .priority _ _ => priorityStep && live
  | .resolveTop => priorityStep && !noStack && live
  | .chooseCast player source _ =>
    priorityStep && live && (state.spellToCast player source).isSome
  | .chooseDiscard player count =>
    cleanup && live && decide (player = state.turn.active ∧
      0 < count ∧ count = state.excessHand)
  | .finishCleanup => cleanup && decide (state.excessHand = 0)
  | .gameOver outcome => decide (state.outcome = some outcome)

/-- A consistent snapshot of the M2 ordinary land/life-spell subset.
This is not a reachability proof or a complete MTG legality predicate. -/
def PlayState.WellFormed (state : PlayState) : Prop :=
  state.game.WellFormed ∧
  0 < state.turn.number ∧
  ¬ (state.turn.number = 1 ∧ state.turn.step = .draw) ∧
  (state.catalog.map CatalogEntry.definitionId).Nodup ∧
  (state.catalog.all fun entry => !entry.definitionId.isEmpty && entry.profile.isSupported) = true ∧
  state.game.objects.all (validObject state) = true ∧
  state.tapped.Nodup ∧ state.tapped.all (validTapped state) = true ∧
  state.stack.map StackEntry.object = (state.game.objectsIn .stack).map GameObject.id ∧
  state.stack.all (validStackEntry state) = true ∧
  validFailedDraw state = true ∧
  validCursor state = true

instance (state : PlayState) : Decidable state.WellFormed := by
  unfold PlayState.WellFormed
  infer_instance

inductive PlayAction where
  | pass (player : PlayerId)
  | playLand (player : PlayerId) (source : ObjectId)
  | activateMana (player : PlayerId) (source : ObjectId)
  | requestCast (player : PlayerId) (source : ObjectId)
  | commitCast (player : PlayerId) (target : Option PlayerId) (payment : ManaPool)
  | cancelCast (player : PlayerId)
  | discard (player : PlayerId) (cards : List ObjectId)
deriving DecidableEq, Repr

inductive PlayError where
  | invalidState
  | wrongCursor
  | wrongPlayer
  | objectNotFound
  | illegalLand
  | illegalMana
  | illegalCast
  | illegalTarget
  | illegalPayment
  | invalidDiscard
  | primitiveFailure (reason : TransitionError)
  | invalidTransition
deriving DecidableEq, Repr

end Mtg.Play
