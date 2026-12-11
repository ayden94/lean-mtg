import Mtg.Rules.Move

namespace Mtg

/-- The caller supplies a recorded random outcome, not a request for the
deterministic kernel to generate randomness. -/
structure ShuffleAction where
  player : PlayerId
  order : List ObjectId
deriving DecidableEq, Repr

structure ShuffleEvent where
  player : PlayerId
  order : List ObjectId
deriving DecidableEq, Repr

structure Reordering (objects : List GameObject) (order : List ObjectId) where
  objectsInOrder : List GameObject
  permutation : objectsInOrder.Perm objects
  idsMatch : objectsInOrder.map GameObject.id = order

def reorderObjects (objects : List GameObject) (order : List ObjectId) :
    Option (Reordering objects order) :=
  match order with
  | [] =>
    match objects with
    | [] => some ⟨[], List.Perm.refl [], rfl⟩
    | _ :: _ => none
  | id :: tail =>
    match extractObject id objects with
    | none => none
    | some extracted =>
      match reorderObjects extracted.remaining tail with
      | none => none
      | some rest => some ⟨extracted.object :: rest.objectsInOrder,
          (List.Perm.cons extracted.object rest.permutation).trans extracted.spec.perm.symm,
          by simp [extracted.spec.sourceId, rest.idsMatch]⟩

def isInLibrary (player : PlayerId) (object : GameObject) : Bool :=
  decide (object.zone = .library player)

def afterShuffle (state : GameState) (player : PlayerId)
    (reordered : List GameObject) : GameState :=
  { state with objects := reordered ++ state.objects.filter (fun object => !isInLibrary player object) }

private theorem filterPartition_perm {α : Type} (predicate : α → Bool) (items : List α) :
    ((items.filter predicate) ++ (items.filter (fun item => !predicate item))).Perm items := by
  induction items with
  | nil => exact List.Perm.refl []
  | cons head tail ih =>
    cases h : predicate head
    · simp only [List.filter_cons, h, Bool.false_eq_true, ↓reduceIte, Bool.not_false]
      exact (List.perm_cons_append_cons head ih.symm).symm
    · simp only [List.filter_cons, h, ↓reduceIte, Bool.not_true, Bool.false_eq_true,
        List.cons_append]
      exact List.Perm.cons head ih

theorem afterShuffle_perm {state : GameState} {player : PlayerId}
    {reordered : List GameObject}
    (permutation : reordered.Perm (state.objectsIn (.library player))) :
    (afterShuffle state player reordered).objects.Perm state.objects := by
  exact (permutation.append_right _).trans (filterPartition_perm (isInLibrary player) state.objects)

theorem afterShuffle_wellFormed {state : GameState} {player : PlayerId}
    {reordered : List GameObject} (validBefore : state.WellFormed)
    (permutation : reordered.Perm (state.objectsIn (.library player))) :
    (afterShuffle state player reordered).WellFormed := by
  have perm := afterShuffle_perm permutation
  refine ⟨(perm.map GameObject.id).nodup_iff.mpr validBefore.1,
    (perm.map (fun object : GameObject => object.card.id)).nodup_iff.mpr validBefore.2.1, ?_⟩
  intro object present
  exact validBefore.2.2 object (perm.mem_iff.mp present)

inductive ShuffleSpec : GameState → ShuffleAction → GameState → ShuffleEvent → Prop where
  | shuffled (state : GameState) (action : ShuffleAction) (ordered : List GameObject)
      (validBefore : state.WellFormed)
      (permutation : ordered.Perm (state.objectsIn (.library action.player)))
      (idsMatch : ordered.map GameObject.id = action.order) :
      ShuffleSpec state action (afterShuffle state action.player ordered)
        ⟨action.player, action.order⟩

structure ShuffleResult (before : GameState) (action : ShuffleAction) where
  after : GameState
  event : ShuffleEvent
  spec : ShuffleSpec before action after event

def applyShuffle (state : GameState) (action : ShuffleAction) :
    Except TransitionError (ShuffleResult state action) :=
  if validBefore : state.WellFormed then
    match reorderObjects (state.objectsIn (.library action.player)) action.order with
    | none => .error .invalidShuffle
    | some result => .ok ⟨afterShuffle state action.player result.objectsInOrder,
        ⟨action.player, action.order⟩,
        .shuffled state action result.objectsInOrder validBefore result.permutation result.idsMatch⟩
  else .error .invalidState

end Mtg
