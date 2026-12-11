import Mtg.Model.Validity
import Mtg.Rules.Extraction

namespace Mtg

inductive Placement where
  | top
  | bottom
deriving DecidableEq, Repr

structure MoveAction where
  source : ObjectId
  destination : Zone
  placement : Placement
  controller : Option PlayerId
deriving DecidableEq, Repr

def Zone.isLibrary : Zone → Bool
  | .library _ => true
  | _ => false

def MoveAction.AllowedFor (action : MoveAction) (source : GameObject) : Prop :=
  source.zone ≠ action.destination ∧
  action.destination.acceptsOwner source.card.owner = true ∧
  action.controller.isSome = action.destination.hasController ∧
  (action.placement = .top ∨ action.destination.isLibrary = true)

instance (action : MoveAction) (source : GameObject) :
    Decidable (action.AllowedFor source) := by
  unfold MoveAction.AllowedFor
  infer_instance

structure MoveEvent where
  oldId : ObjectId
  newId : ObjectId
  cardId : CardId
  fromZone : Zone
  toZone : Zone
deriving DecidableEq, Repr

inductive TransitionError where
  | invalidState
  | objectNotFound
  | invalidMove
  | invalidShuffle
deriving DecidableEq, Repr

/-- Ordinary CR 400.7 and 122.2: retain the physical card but no old object
identity or counters. Exceptional continuity is not modeled yet. -/
def newObject (state : GameState) (action : MoveAction) (source : GameObject) : GameObject :=
  { id := ⟨state.nextObjectId⟩, card := source.card, zone := action.destination,
    controller := action.controller, counters := [] }

def placeObject (placement : Placement) (object : GameObject) :
    List GameObject → List GameObject
  | objects => match placement with
    | .top => object :: objects
    | .bottom => objects ++ [object]

def afterMove (state : GameState) (action : MoveAction)
    (source : GameObject) (remaining : List GameObject) : GameState :=
  { state with
    nextObjectId := state.nextObjectId + 1
    objects := placeObject action.placement (newObject state action source) remaining }

def moveEvent (state : GameState) (action : MoveAction) (source : GameObject) : MoveEvent :=
  { oldId := source.id, newId := ⟨state.nextObjectId⟩, cardId := source.card.id,
    fromZone := source.zone, toZone := action.destination }

theorem GameState.freshId_isNew {state : GameState} (valid : state.WellFormed)
    {object : GameObject} (present : object ∈ state.objects) :
    object.id ≠ ⟨state.nextObjectId⟩ := by
  intro equal
  exact Nat.ne_of_lt (valid.2.2 object present).1 (congrArg ObjectId.value equal)

theorem placeObject_perm_cons (placement : Placement) (object : GameObject)
    (remaining : List GameObject) :
    (placeObject placement object remaining).Perm (object :: remaining) := by
  cases placement with
  | top => exact List.Perm.refl _
  | bottom => exact List.perm_append_comm

theorem afterMove_wellFormed {state : GameState} {action : MoveAction}
    {source : GameObject} {remaining : List GameObject}
    (validBefore : state.WellFormed)
    (extracted : Extracts action.source state.objects source remaining)
    (allowed : action.AllowedFor source) :
    (afterMove state action source remaining).WellFormed := by
  let moved := newObject state action source
  have permPlaced : (afterMove state action source remaining).objects.Perm (moved :: remaining) :=
    placeObject_perm_cons action.placement moved remaining
  have oldIds := (extracted.perm.map GameObject.id).nodup_iff.mp validBefore.1
  have oldCards := (extracted.perm.map (fun object : GameObject => object.card.id)).nodup_iff.mp
    validBefore.2.1
  have fresh : moved.id ∉ remaining.map GameObject.id := by
    intro present
    obtain ⟨object, hMember, hId⟩ := List.mem_map.mp present
    exact state.freshId_isNew validBefore
      (extracted.perm.mem_iff.mpr (List.mem_cons_of_mem source hMember)) hId
  have ids : (moved.id :: remaining.map GameObject.id).Nodup :=
    List.nodup_cons.mpr ⟨fresh, (List.nodup_cons.mp oldIds).2⟩
  have cards : (moved.card.id :: remaining.map (fun object : GameObject => object.card.id)).Nodup :=
    oldCards
  refine ⟨(permPlaced.map GameObject.id).nodup_iff.mpr ids,
    (permPlaced.map (fun object : GameObject => object.card.id)).nodup_iff.mpr cards, ?_⟩
  intro object present
  change object.WellFormed (state.nextObjectId + 1)
  rcases List.mem_cons.mp (permPlaced.mem_iff.mp present) with hMoved | hRemaining
  · subst object
    have sourceValid := validBefore.2.2 source (extracted.perm.mem_iff.mpr List.mem_cons_self)
    rcases sourceValid with ⟨_, _, _, hDefinition, hName, _, _⟩
    exact ⟨Nat.lt_succ_self _, allowed.2.1, allowed.2.2.1, hDefinition, hName,
      List.nodup_nil, by simp [moved, newObject]⟩
  · have oldValid := validBefore.2.2 object
      (extracted.perm.mem_iff.mpr (List.mem_cons_of_mem source hRemaining))
    exact ⟨Nat.lt_succ_of_lt oldValid.1, oldValid.2⟩

/-- A supported ordinary move has a relational extraction witness, an allowed
destination and a structurally valid output. This is not casting legality. -/
inductive MoveSpec : GameState → MoveAction → GameState → MoveEvent → Prop where
  | moved (state : GameState) (action : MoveAction) (source : GameObject)
      (remaining : List GameObject)
      (validBefore : state.WellFormed)
      (extracted : Extracts action.source state.objects source remaining)
      (allowed : action.AllowedFor source)
      (validAfter : (afterMove state action source remaining).WellFormed) :
      MoveSpec state action (afterMove state action source remaining) (moveEvent state action source)

structure MoveResult (before : GameState) (action : MoveAction) where
  after : GameState
  event : MoveEvent
  spec : MoveSpec before action after event

def applyMove (state : GameState) (action : MoveAction) :
    Except TransitionError (MoveResult state action) :=
  if validBefore : state.WellFormed then
    match extractObject action.source state.objects with
    | none => .error .objectNotFound
    | some extracted =>
      if allowed : action.AllowedFor extracted.object then
        let after := afterMove state action extracted.object extracted.remaining
        .ok ⟨after, moveEvent state action extracted.object,
          .moved state action extracted.object extracted.remaining validBefore
            extracted.spec allowed (afterMove_wellFormed validBefore extracted.spec allowed)⟩
      else .error .invalidMove
  else .error .invalidState

end Mtg
