import Mtg.Mechanics.Faces

namespace Mtg.Tests.M5
open Mtg.Mechanics

private def expect (name : String) (holds : Bool) : IO Unit :=
  unless holds do throw (IO.userError name)

private def unwrap {α : Type} (result : Except FaceError α) : IO α :=
  match result with
  | .ok value => pure value
  | .error reason => throw (IO.userError (reprStr reason))

def runFaceTests : IO Unit := do
  let owner : Seat := ⟨1⟩
  let other : Seat := ⟨2⟩
  let front : Face := { characteristics := {
    name := "Front", cardTypes := ["Creature"], power := some 3, toughness := some 3 } }
  let back : Face := { characteristics := {
    name := "Back", cardTypes := ["Creature"], power := some 4, toughness := some 4 } }
  let original : FacedObject := ⟨⟨1⟩, owner, ⟨front, .single⟩, .battlefield, .front⟩

  let hidden ← unwrap original.turnDown
  expect "Face-down view: only the controller can inspect the definition; public value is anonymous"
    (decide (hidden.inspectDefinition other = none ∧
      hidden.inspectDefinition owner = some original.definition ∧
      hidden.publicCharacteristics.map Evaluated.characteristics =
        some Face.unnamedCreature.characteristics))
  let revealed ← unwrap (hidden.turnUp owner)
  expect "Turn up: supported card -> original face and same object"
    (decide (revealed = original))

  let double := { original with definition := ⟨front, .transforming back⟩ }
  let transformed ← unwrap double.transform
  expect "Transform: back face on battlefield but front outside stack and battlefield"
    (decide (transformed.id = original.id ∧ transformed.activeFace = some back ∧
      ({ transformed with zone := .elsewhere } : FacedObject).activeFace = some front))

  let board := [hidden, { original with id := ⟨2⟩ }].filterMap FacedObject.publicCharacteristics
  let evaluated := evaluateLayers board [
    { id := 1, timestamp := 1, selector := .object hidden.id, changes := [.adjustStats 5 5] }]
  let some copy := evaluated.copyModification hidden.id
    | throw (IO.userError "copy: source is absent")
  let copied := evaluateLayers board [
    { id := 2, timestamp := 1, selector := .object ⟨2⟩, changes := [copy] }]
  expect "Copy face-down permanent: only the anonymous 2/2 is copied, without later stat changes"
    (decide (copied.copiable[1]?.map Evaluated.characteristics =
      some Face.unnamedCreature.characteristics))
  IO.println "Passed M5 face visibility, transform identity and face-down copy regressions."

end Mtg.Tests.M5
