import Mtg.Model.State

namespace Mtg

/-- Relational specification: remove exactly the first matching object without
reordering the other objects. -/
inductive Extracts (wanted : ObjectId) :
    List GameObject → GameObject → List GameObject → Prop where
  | here {object remaining} (hMatch : object.id = wanted) :
      Extracts wanted (object :: remaining) object remaining
  | later {head tail object remaining} (different : head.id ≠ wanted)
      (rest : Extracts wanted tail object remaining) :
      Extracts wanted (head :: tail) object (head :: remaining)

structure Extraction (wanted : ObjectId) (objects : List GameObject) where
  object : GameObject
  remaining : List GameObject
  spec : Extracts wanted objects object remaining

def extractObject (wanted : ObjectId) (objects : List GameObject) :
    Option (Extraction wanted objects) :=
  match objects with
  | [] => none
  | head :: tail =>
    if hMatch : head.id = wanted then
      some ⟨head, tail, .here hMatch⟩
    else
      match extractObject wanted tail with
      | none => none
      | some result =>
        some ⟨result.object, head :: result.remaining, .later hMatch result.spec⟩

theorem Extracts.sourceId {wanted objects object remaining}
    (spec : Extracts wanted objects object remaining) : object.id = wanted := by
  induction spec with
  | here hMatch => exact hMatch
  | later _ _ ih => exact ih

theorem Extracts.perm {wanted objects object remaining}
    (spec : Extracts wanted objects object remaining) :
    objects.Perm (object :: remaining) := by
  induction spec with
  | here _ => exact List.Perm.refl _
  | later _ _ ih => exact (List.Perm.cons _ ih).trans (List.Perm.swap _ _ _)

end Mtg
