import Mtg.Mechanics.Layers

namespace Mtg.Tests.M5
open Mtg.Mechanics

private def expect (name : String) (holds : Bool) : IO Unit :=
  unless holds do throw (IO.userError name)

private def permanent (id : Nat) (kind : String) : Evaluated :=
  ⟨⟨id⟩, ⟨1⟩, { name := s!"Fixture {id}", cardTypes := [kind] }, [], []⟩

private def rule (id time : Nat) (selector : Selector) (changes : List Modification) :
    ContinuousEffect :=
  { id, timestamp := time, selector, changes }

def runLayerTests : IO Unit := do
  let board := [permanent 1 "Artifact", permanent 2 "Land"]
  let animate := rule 1 1 (.hasType "Land") [.addType "Creature", .setStats 2 2]
  let land := rule 2 2 (.object ⟨1⟩) [.addType "Land"]
  let resolved := evaluateLayers board [animate, land]
  expect "Layer dependencies: later effect creates eligible targets -> earlier animation follows it"
    (resolved.evaluated.all fun object =>
      object.characteristics.cardTypes.contains "Creature" &&
        decide (object.characteristics.power = some 2))
  expect "Copiable values: type and stat changes in later layers -> leave copiable values intact"
    (decide (resolved.copiable = board))

  let white := { permanent 3 "Creature" with characteristics := {
    (permanent 3 "Creature").characteristics with colors := [.white] } }
  let blue := { permanent 4 "Creature" with characteristics := {
    (permanent 4 "Creature").characteristics with colors := [.blue] } }
  let toBlue := rule 1 1 (.hasColor .white) [.setColors [.blue]]
  let toWhite := rule 2 2 (.hasColor .blue) [.setColors [.white]]
  let cycle := evaluateLayers [white, blue] [toWhite, toBlue]
  let reversed := evaluateLayers [white, blue]
    [{ toWhite with timestamp := 1 }, { toBlue with timestamp := 2 }]
  expect "Layer dependencies: mutual color dependency -> timestamps determine the actual final color"
    (decide (cycle.evaluated.map (·.characteristics.colors) = [[.white], [.white]] ∧
      reversed.evaluated.map (·.characteristics.colors) = [[.blue], [.blue]]))

  let grow := rule 3 3 (.object ⟨2⟩) [.setStats 5 5]
  let shrink := rule 4 1 (.object ⟨2⟩) [.adjustStats (-2) (-1)]
  let twoSets := evaluateLayers board [grow, shrink, animate, land]
  expect "Stat sublayers: set stats then earlier-timestamp adjustment -> 3/4"
    (decide (twoSets.evaluated[1]?.map (fun object =>
      (object.characteristics.power, object.characteristics.toughness)) = some (some 3, some 4)))
  IO.println "Passed M5 characteristic layer, dependency and copy-boundary regressions."

end Mtg.Tests.M5
