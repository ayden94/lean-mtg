import Mtg.Model.State

namespace Mtg

def Zone.acceptsOwner (zone : Zone) (owner : PlayerId) : Bool :=
  match zone with
  | .library player | .hand player | .graveyard player => decide (owner = player)
  | .battlefield | .stack | .exile | .command => true

def Zone.hasController : Zone → Bool
  | .battlefield | .stack => true
  | .library _ | .hand _ | .graveyard _ | .exile | .command => false

def Counter.WellFormed (counter : Counter) : Prop :=
  counter.kind ≠ "" ∧ 0 < counter.amount

instance (counter : Counter) : Decidable counter.WellFormed := by
  unfold Counter.WellFormed
  infer_instance

/-- Structural legality for the supported ordinary-card subset, not action legality. -/
def GameObject.WellFormed (object : GameObject) (nextObjectId : Nat) : Prop :=
  object.id.value < nextObjectId ∧
  object.zone.acceptsOwner object.card.owner = true ∧
  object.controller.isSome = object.zone.hasController ∧
  object.card.definitionId ≠ "" ∧
  object.card.characteristics.name ≠ "" ∧
  (object.counters.map Counter.kind).Nodup ∧
  (∀ counter ∈ object.counters, counter.WellFormed)

instance (object : GameObject) (nextObjectId : Nat) :
    Decidable (object.WellFormed nextObjectId) := by
  unfold GameObject.WellFormed
  infer_instance

def GameState.WellFormed (state : GameState) : Prop :=
  (state.objects.map GameObject.id).Nodup ∧
  (state.objects.map (fun object => object.card.id)).Nodup ∧
  (∀ object ∈ state.objects, object.WellFormed state.nextObjectId)

instance (state : GameState) : Decidable state.WellFormed := by
  unfold GameState.WellFormed
  infer_instance

end Mtg
