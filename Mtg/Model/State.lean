import Std
import Mtg.Life

namespace Mtg

/-- A persistent physical card occurrence, not an Oracle definition or an object. -/
structure CardId where
  value : Nat
deriving DecidableEq, Repr

/-- The identity of an object in its current zone (CR 400.7 baseline). -/
structure ObjectId where
  value : Nat
deriving DecidableEq, Repr

inductive Zone where
  | library (player : PlayerId)
  | hand (player : PlayerId)
  | battlefield
  | graveyard (player : PlayerId)
  | stack
  | exile
  | command
deriving DecidableEq, Repr

inductive Color where
  | white | blue | black | red | green
deriving DecidableEq, Repr

/-- Base descriptors only; characteristic-defining abilities and continuous
effects are not evaluated by the M1 model. -/
structure Characteristics where
  name : String
  manaCost : Option String := none
  colors : List Color := []
  colorIndicator : List Color := []
  supertypes : List String := []
  cardTypes : List String := []
  subtypes : List String := []
  rulesTextRef : Option String := none
  abilityRefs : List String := []
  power : Option Int := none
  toughness : Option Int := none
  loyalty : Option Nat := none
  defense : Option Nat := none
deriving DecidableEq, Repr

structure PhysicalCard where
  id : CardId
  definitionId : String
  owner : PlayerId
  characteristics : Characteristics
deriving DecidableEq, Repr

structure Counter where
  kind : String
  amount : Nat
deriving DecidableEq, Repr

structure GameObject where
  id : ObjectId
  card : PhysicalCard
  zone : Zone
  controller : Option PlayerId
  counters : List Counter := []
deriving DecidableEq, Repr

/-- The list order restricted to a zone is its top-to-bottom order.
`nextObjectId` is a monotonic allocator, not the number of objects in play. -/
structure GameState where
  life : LifeState
  nextObjectId : Nat
  objects : List GameObject
deriving DecidableEq, Repr

def GameState.objectsIn (state : GameState) (zone : Zone) : List GameObject :=
  state.objects.filter fun object => decide (object.zone = zone)

def GameState.findObject (state : GameState) (id : ObjectId) : Option GameObject :=
  state.objects.find? fun object => decide (object.id = id)

end Mtg
