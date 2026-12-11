import Mtg.Rules.Step
import Mtg.Proofs.Move

namespace Mtg

private theorem reordered_inLibrary {state : GameState} {player : PlayerId}
    {reordered : List GameObject} (permutation : reordered.Perm (state.objectsIn (.library player)))
    {object : GameObject} (present : object ∈ reordered) : object.zone = .library player :=
  of_decide_eq_true (List.mem_filter.mp (permutation.mem_iff.mp present)).2

theorem afterShuffle_libraryOrder {state : GameState} {player : PlayerId}
    {reordered : List GameObject}
    (permutation : reordered.Perm (state.objectsIn (.library player))) :
    (afterShuffle state player reordered).objectsIn (.library player) = reordered := by
  change (reordered ++ state.objects.filter (fun object => !isInLibrary player object)).filter
    (isInLibrary player) = reordered
  rw [List.filter_append]
  have ordered : reordered.filter (isInLibrary player) = reordered :=
    List.filter_eq_self.mpr fun object present =>
      by simp [isInLibrary, reordered_inLibrary permutation present]
  have noOther : (state.objects.filter (fun object => !isInLibrary player object)).filter
      (isInLibrary player) = [] := by
    apply List.filter_eq_nil_iff.mpr
    intro object present inLibrary
    have outside := (List.mem_filter.mp present).2
    simp [inLibrary] at outside
  rw [ordered, noOther, List.append_nil]

theorem afterShuffle_otherZone {state : GameState} {player : PlayerId}
    {reordered : List GameObject} (zone : Zone) (different : zone ≠ .library player)
    (permutation : reordered.Perm (state.objectsIn (.library player))) :
    (afterShuffle state player reordered).objectsIn zone = state.objectsIn zone := by
  unfold GameState.objectsIn afterShuffle
  rw [List.filter_append]
  have noOther : reordered.filter (fun object => decide (object.zone = zone)) = [] := by
    apply List.filter_eq_nil_iff.mpr
    intro object present otherZone
    exact different ((of_decide_eq_true otherZone).symm.trans
      (reordered_inLibrary permutation present))
  rw [noOther, List.nil_append, List.filter_filter]
  apply List.filter_congr
  intro object _
  by_cases inZone : object.zone = zone
  · simp [isInLibrary, inZone, different]
  · simp [inZone]

theorem ShuffleSpec.preservesObjects {before action after event}
    (spec : ShuffleSpec before action after event) : after.objects.Perm before.objects := by
  cases spec with
  | shuffled _ _ permutation _ => exact afterShuffle_perm permutation

theorem ShuffleSpec.preservesWellFormed {before action after event}
    (spec : ShuffleSpec before action after event) : after.WellFormed := by
  cases spec with
  | shuffled _ validBefore permutation _ => exact afterShuffle_wellFormed validBefore permutation

theorem ShuffleSpec.matchesOrder {before action after event}
    (spec : ShuffleSpec before action after event) :
    (after.objectsIn (.library action.player)).map GameObject.id = action.order := by
  cases spec with
  | shuffled _ _ permutation idsMatch =>
    rw [afterShuffle_libraryOrder permutation]
    exact idsMatch

theorem ShuffleSpec.preservesOtherZone {before action after event}
    (spec : ShuffleSpec before action after event) (zone : Zone)
    (different : zone ≠ .library action.player) :
    after.objectsIn zone = before.objectsIn zone := by
  cases spec with
  | shuffled _ _ permutation _ => exact afterShuffle_otherZone zone different permutation

theorem StepSpec.preservesWellFormed {before action after event}
    (spec : StepSpec before action after event) : after.WellFormed := by
  cases spec with
  | move spec => exact spec.preservesWellFormed
  | shuffle spec => exact spec.preservesWellFormed

theorem StepSpec.preservesPhysicalCards {before action after event}
    (spec : StepSpec before action after event) :
    (before.objects.map GameObject.card).Perm (after.objects.map GameObject.card) := by
  cases spec with
  | move spec => exact spec.preservesPhysicalCards
  | shuffle spec => exact (spec.preservesObjects.map GameObject.card).symm

end Mtg
