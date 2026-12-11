import Mtg

namespace Mtg.Tests.M2
open Mtg.Play

def zeroCost : ManaCost := ⟨0, ManaPool.empty⟩
def blackCost : ManaPool := { black := 1 }
def whiteCost : ManaPool := { white := 1 }
def lossPayment : ManaPool := { black := 1, colorless := 1 }

def catalog : List CatalogEntry := [
  ⟨"swamp", .basicLand .black⟩,
  ⟨"plains", .basicLand .white⟩,
  ⟨"wastes", .basicLand .colorless⟩,
  ⟨"loss", .lifeSpell ⟨.sorcery, ⟨1, blackCost⟩, .opponent,
    [⟨.target, .loseLife 4⟩]⟩⟩,
  ⟨"gain", .lifeSpell ⟨.instant, ⟨0, whiteCost⟩, .player,
    [⟨.target, .gainLife 3⟩]⟩⟩,
  ⟨"recovery", .lifeSpell ⟨.sorcery, zeroCost, .none,
    [⟨.controller, .loseLife 4⟩, ⟨.controller, .gainLife 5⟩]⟩⟩,
  ⟨"mutual", .lifeSpell ⟨.sorcery, zeroCost, .opponent,
    [⟨.controller, .loseLife 3⟩, ⟨.target, .loseLife 3⟩]⟩⟩]

def makeCard (id : Nat) (owner : PlayerId) (zone : Zone)
    (descriptor : String × String) : GameObject :=
  { id := ⟨id⟩
    card := {
      id := ⟨100 + id⟩
      definitionId := descriptor.1
      owner := owner
      characteristics := { name := descriptor.1, cardTypes := [descriptor.2] } }
    zone := zone
    controller := none }

def fixture : PlayState :=
  { game := {
      life := ⟨20, 20⟩
      nextObjectId := 20
      objects := [
        makeCard 1 .p1 (.hand .p1) ("swamp", "Land"),
        makeCard 2 .p1 (.hand .p1) ("loss", "Sorcery"),
        makeCard 3 .p1 (.hand .p1) ("recovery", "Sorcery"),
        { (makeCard 4 .p1 .battlefield ("swamp", "Land")) with controller := some .p1 },
        { (makeCard 5 .p1 .battlefield ("wastes", "Land")) with controller := some .p1 },
        { (makeCard 6 .p2 .battlefield ("plains", "Land")) with controller := some .p2 },
        makeCard 7 .p2 (.hand .p2) ("gain", "Instant"),
        makeCard 8 .p1 (.library .p1) ("plains", "Land"),
        makeCard 9 .p1 (.library .p1) ("swamp", "Land"),
        makeCard 10 .p2 (.library .p2) ("plains", "Land"),
        makeCard 11 .p1 (.hand .p1) ("mutual", "Sorcery"),
        makeCard 12 .p2 (.hand .p2) ("loss", "Sorcery"),
        makeCard 13 .p1 (.hand .p1) ("plains", "Land")] }
    turn := ⟨2, .p1, .precombatMain, false⟩
    cursor := .priority .p1 false
    catalog := catalog }

def assertTrue (label : String) (condition : Bool) : IO Unit :=
  unless condition do throw (IO.userError label)

def requireRun (label : String) (result : Except PlayError RunResult) : IO RunResult :=
  match result with
  | .ok success => pure success
  | .error reason => throw (IO.userError s!"{label}: unexpected {reprStr reason}")

def act (state : PlayState) (action : PlayAction) (fuel : Nat := 10) : IO RunResult :=
  requireRun (reprStr action) (perform state action fuel)

def resume (state : PlayState) (fuel : Nat := 10) : IO RunResult :=
  requireRun "advance" (advance state fuel)

def isError (result : Except PlayError α) (reason : PlayError) : Bool :=
  match result with
  | .ok _ => false
  | .error error => decide (error = reason)

def idsIn (state : PlayState) (zone : Zone) : List Nat :=
  (state.game.objectsIn zone).map fun object => object.id.value

def passPair (state : PlayState) (holder : PlayerId) : IO RunResult := do
  let first ← act state (.pass holder)
  act first.state (.pass holder.other)

end Mtg.Tests.M2
