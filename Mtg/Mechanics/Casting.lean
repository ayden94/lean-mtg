import Mtg.Play.Mana

namespace Mtg.Mechanics
open Mtg.Play (ManaCost ManaPool)

structure CostOption where
  id : Nat
  mana : ManaCost
deriving DecidableEq, Repr

structure CastingCosts where
  normal : Option ManaCost
  alternatives : List CostOption := []
  optionalAdditional : List CostOption := []
  requiredAdditional : List ManaCost := []
  increases : List ManaCost := []
  genericReduction : Nat := 0
  minimumTotal : Nat := 0
deriving DecidableEq, Repr

structure CostSelection where
  alternative : Option Nat := none
  additional : List Nat := []
deriving DecidableEq, Repr

structure LockedCost where
  selection : CostSelection
  mana : ManaCost
deriving DecidableEq, Repr

inductive CastingError where
  | invalidCostProfile | unavailableAlternative | invalidAdditional | noManaCost | illegalPayment
deriving DecidableEq, Repr

private def addCosts (left right : ManaCost) : ManaCost :=
  let l := left.required
  let r := right.required
  ⟨left.generic + right.generic,
    ⟨l.white + r.white, l.blue + r.blue, l.black + r.black, l.red + r.red,
      l.green + r.green, l.colorless + r.colorless⟩⟩

-- The supplied option lists are the choices made eligible by the casting
-- permission. The normal cost is not used when an alternative is selected.
def lockCastingCost (costs : CastingCosts) (selection : CostSelection) :
    Except CastingError LockedCost := do
  unless (costs.alternatives.map CostOption.id).Nodup ∧
      (costs.optionalAdditional.map CostOption.id).Nodup do throw .invalidCostProfile
  let base ← match selection.alternative with
    | none =>
      match costs.normal with
      | some cost => pure cost
      | none => throw .noManaCost
    | some id =>
      match costs.alternatives.find? (fun option => option.id == id) with
      | some option => pure option.mana
      | none => throw .unavailableAlternative
  unless selection.additional.Nodup do throw .invalidAdditional
  let extras ← selection.additional.mapM fun id => do
    let some option := costs.optionalAdditional.find? (fun option => option.id == id)
      | throw .invalidAdditional
    return option.mana
  let total := (costs.requiredAdditional ++ extras ++ costs.increases).foldl addCosts base
  let generic := max (total.generic - costs.genericReduction)
    (costs.minimumTotal - total.required.total)
  return ⟨selection, { total with generic }⟩

def LockedCost.pay (cost : LockedCost) (pool payment : ManaPool) :
    Except CastingError ManaPool :=
  if cost.mana.Accepts pool payment then .ok (pool.subtract payment) else .error .illegalPayment

theorem LockedCost.pay_requiresExact (cost : LockedCost) (pool payment remaining : ManaPool)
    (paid : cost.pay pool payment = .ok remaining) : cost.mana.Accepts pool payment := by
  unfold pay at paid
  split at paid <;> simp_all

end Mtg.Mechanics
