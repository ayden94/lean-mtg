import Mtg.Rules.Move

namespace Mtg

theorem MoveSpec.preservesWellFormed {before action after event}
    (spec : MoveSpec before action after event) : after.WellFormed := by
  cases spec with
  | moved _ _ _ _ _ validAfter => exact validAfter

theorem MoveSpec.preservesPhysicalCards {before action after event}
    (spec : MoveSpec before action after event) :
    (before.objects.map GameObject.card).Perm (after.objects.map GameObject.card) := by
  cases spec with
  | moved source remaining _ extracted _ _ =>
    have placed := (placeObject_perm_cons action.placement
      (newObject before action source) remaining).map GameObject.card
    exact (extracted.perm.map GameObject.card).trans placed.symm

theorem MoveSpec.freshObjectId {before action after event}
    (spec : MoveSpec before action after event) :
    ∀ object ∈ before.objects, object.id ≠ event.newId := by
  cases spec with
  | moved _ _ validBefore _ _ _ =>
    intro object present
    exact GameState.freshId_isNew validBefore present

theorem MoveSpec.removesOldObjectId {before action after event}
    (spec : MoveSpec before action after event) :
    event.oldId ∉ after.objects.map GameObject.id := by
  cases spec with
  | moved source remaining validBefore extracted _ _ =>
    have priorIds := (extracted.perm.map GameObject.id).nodup_iff.mp validBefore.1
    have noOldId := (List.nodup_cons.mp priorIds).1
    have placed := (placeObject_perm_cons action.placement
      (newObject before action source) remaining).map GameObject.id
    intro present
    rcases List.mem_cons.mp (placed.mem_iff.mp present) with equal | inRemaining
    · exact GameState.freshId_isNew validBefore
        (extracted.perm.mem_iff.mpr List.mem_cons_self) equal
    · exact noOldId inRemaining

theorem MoveSpec.resetsCounters {before action after event}
    (spec : MoveSpec before action after event) :
    ∃ object ∈ after.objects, object.id = event.newId ∧
      object.card.id = event.cardId ∧ object.counters = [] := by
  cases spec with
  | moved source remaining _ _ _ _ =>
    let object := newObject before action source
    refine ⟨object, ?_, rfl, rfl, rfl⟩
    exact (placeObject_perm_cons action.placement object remaining).mem_iff.mpr List.mem_cons_self

theorem MoveSpec.preservesLife {before action after event}
    (spec : MoveSpec before action after event) : after.life = before.life := by
  cases spec
  rfl

theorem MoveSpec.advancesAllocator {before action after event}
    (spec : MoveSpec before action after event) :
    after.nextObjectId = before.nextObjectId + 1 := by
  cases spec
  rfl

end Mtg
