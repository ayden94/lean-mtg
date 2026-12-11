import Mtg.Model.State

namespace Mtg

/-- Default visibility of ordinary face-up cards, without look/reveal effects. -/
def Zone.isVisibleTo (zone : Zone) (viewer : PlayerId) : Bool :=
  match zone with
  | .library _ => false
  | .hand owner => decide (viewer = owner)
  | .battlefield | .graveyard _ | .stack | .exile | .command => true

structure VisibleObject where
  id : ObjectId
  definitionId : String
  owner : PlayerId
  characteristics : Characteristics
  zone : Zone
  controller : Option PlayerId
  counters : List Counter
deriving DecidableEq, Repr

structure PlayerView where
  life : LifeState
  playerOneLibrarySize : Nat
  playerTwoLibrarySize : Nat
  playerOneHandSize : Nat
  playerTwoHandSize : Nat
  visibleObjects : List VisibleObject
deriving DecidableEq, Repr

def GameObject.visibleDescription (object : GameObject) : VisibleObject :=
  { id := object.id, definitionId := object.card.definitionId, owner := object.card.owner,
    characteristics := object.card.characteristics, zone := object.zone,
    controller := object.controller, counters := object.counters }

/-- Do not project persistent physical IDs into a player-facing view. -/
def GameState.viewFor (state : GameState) (viewer : PlayerId) : PlayerView :=
  { life := state.life
    playerOneLibrarySize := (state.objectsIn (.library .p1)).length
    playerTwoLibrarySize := (state.objectsIn (.library .p2)).length
    playerOneHandSize := (state.objectsIn (.hand .p1)).length
    playerTwoHandSize := (state.objectsIn (.hand .p2)).length
    visibleObjects := (state.objects.filter (fun object => object.zone.isVisibleTo viewer)).map
      GameObject.visibleDescription }

end Mtg
