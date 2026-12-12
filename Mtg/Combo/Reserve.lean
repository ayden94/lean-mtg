import Mtg.Combo.State

namespace Mtg.Play

def ManaPool.zipWith (f : Nat → Nat → Nat) (x y : ManaPool) : ManaPool :=
  ⟨f x.white y.white, f x.blue y.blue, f x.black y.black,
    f x.red y.red, f x.green y.green, f x.colorless y.colorless⟩

def ManaPool.plus : ManaPool → ManaPool → ManaPool :=
  ManaPool.zipWith (· + ·)

def ManaPool.cap : ManaPool → ManaPool → ManaPool :=
  ManaPool.zipWith min

def ManaPool.scale (pool : ManaPool) (n : Nat) : ManaPool :=
  ⟨pool.white * n, pool.blue * n, pool.black * n, pool.red * n, pool.green * n, pool.colorless * n⟩

def PlayerMana.plus (x y : PlayerMana) : PlayerMana :=
  ⟨x.p1.plus y.p1, x.p2.plus y.p2⟩

def PlayerMana.cap (x y : PlayerMana) : PlayerMana :=
  ⟨x.p1.cap y.p1, x.p2.cap y.p2⟩

def PlayerMana.subtract (x y : PlayerMana) : PlayerMana :=
  ⟨x.p1.subtract y.p1, x.p2.subtract y.p2⟩

def PlayerMana.scale (x : PlayerMana) (n : Nat) : PlayerMana :=
  ⟨x.p1.scale n, x.p2.scale n⟩

def PlayerMana.Within (x y : PlayerMana) : Prop :=
  x.p1.Within y.p1 ∧ x.p2.Within y.p2

instance (x y : PlayerMana) : Decidable (x.Within y) := by
  unfold PlayerMana.Within
  infer_instance

private theorem pool_cap_of_within (x demand : ManaPool) (h : demand.Within x) :
    x.cap demand = demand := by
  rcases x with ⟨xw, xu, xb, xr, xg, xc⟩
  rcases demand with ⟨dw, du, db, dr, dg, dc⟩
  rcases h with ⟨hw, hu, hb, hr, hg, hc⟩
  simp [ManaPool.cap, ManaPool.zipWith, Nat.min_eq_right hw, Nat.min_eq_right hu,
    Nat.min_eq_right hb, Nat.min_eq_right hr, Nat.min_eq_right hg, Nat.min_eq_right hc]

private theorem pool_within_plus (x delta demand : ManaPool) (h : demand.Within x) :
    demand.Within (x.plus delta) := by
  rcases h with ⟨hw, hu, hb, hr, hg, hc⟩
  exact ⟨by simp [ManaPool.plus, ManaPool.zipWith]; omega,
    by simp [ManaPool.plus, ManaPool.zipWith]; omega,
    by simp [ManaPool.plus, ManaPool.zipWith]; omega,
    by simp [ManaPool.plus, ManaPool.zipWith]; omega,
    by simp [ManaPool.plus, ManaPool.zipWith]; omega,
    by simp [ManaPool.plus, ManaPool.zipWith]; omega⟩

private theorem pool_subtract_plus (x delta demand : ManaPool) (h : demand.Within x) :
    (x.plus delta).subtract demand = (x.subtract demand).plus delta := by
  rcases h with ⟨hw, hu, hb, hr, hg, hc⟩
  simp only [ManaPool.plus, ManaPool.zipWith, ManaPool.subtract, ManaPool.mk.injEq]
  omega

theorem PlayerMana.cap_of_within (x demand : PlayerMana) (h : demand.Within x) :
    x.cap demand = demand := by
  cases demand
  simp [cap, pool_cap_of_within _ _ h.1, pool_cap_of_within _ _ h.2]

theorem PlayerMana.within_plus (x delta demand : PlayerMana) (h : demand.Within x) :
    demand.Within (x.plus delta) :=
  ⟨pool_within_plus _ _ _ h.1, pool_within_plus _ _ _ h.2⟩

theorem PlayerMana.subtract_plus (x delta demand : PlayerMana) (h : demand.Within x) :
    (x.plus delta).subtract demand = (x.subtract demand).plus delta := by
  simp [plus, subtract, pool_subtract_plus _ _ _ h.1, pool_subtract_plus _ _ _ h.2]

theorem PlayerMana.plus_assoc (x y z : PlayerMana) :
    (x.plus y).plus z = x.plus (y.plus z) := by
  simp [plus, ManaPool.plus, ManaPool.zipWith, Nat.add_assoc]

theorem PlayerMana.plus_empty (x : PlayerMana) : x.plus .empty = x := by
  rcases x with ⟨⟨_, _, _, _, _, _⟩, ⟨_, _, _, _, _, _⟩⟩
  simp [plus, ManaPool.plus, ManaPool.zipWith, PlayerMana.empty, ManaPool.empty]

theorem PlayerMana.scale_zero (x : PlayerMana) : x.scale 0 = .empty := by
  simp [scale, ManaPool.scale, PlayerMana.empty, ManaPool.empty]

theorem PlayerMana.scale_add (x : PlayerMana) (a b : Nat) :
    x.scale (a + b) = (x.scale a).plus (x.scale b) := by
  simp [scale, ManaPool.scale, plus, ManaPool.plus, ManaPool.zipWith, Nat.mul_add]

end Mtg.Play

namespace Mtg.Combo
open Mtg.Play (PlayerMana)

def Action.paymentDemand : Action → PlayerMana
  | .activate actor _ _ _ payment => PlayerMana.empty.set actor payment
  | _ => .empty

def State.addManaReserve (s : State) (extra : PlayerMana) : State :=
  { s with mana := s.mana.plus extra }

def State.addMarkReserve (s : State) (id : ObjectId) (extra : Nat) : State :=
  { s with damage := s.damage.map fun mark =>
    if mark.object = id then { mark with amount := mark.amount + extra } else mark }

def State.indestructible (s : State) (id : ObjectId) : Bool :=
  (s.permanent id).any (fun (_, profile) => profile.indestructible)

def State.markReserve (s : State) : Option DamageMark :=
  match s.damage with
  | [mark] =>
    if 0 < mark.amount && s.indestructible mark.object then
      some { mark with amount := mark.amount - 1 }
    else none
  | _ => none

structure Preparation where
  core : State
  mana : PlayerMana
  damage : Option DamageMark

/-- Mana above the exact proposed payment is unobserved until it is restored.
Only a positive singleton mark on an indestructible permanent is factored;
that amount cannot affect the supported instructions or lethal-damage SBA. -/
def State.prepare (s : State) (action : Action) : Preparation :=
  let mana := s.mana.cap action.paymentDemand
  let damage := s.markReserve
  { core := { s with mana, damage := damage.elim s.damage (fun mark => [⟨mark.object, 1⟩]) }
    mana := s.mana.subtract mana
    damage }

def Preparation.restore (prep : Preparation) (s : State) : State :=
  let withMana := if s.cursor = .stepEnded then s else s.addManaReserve prep.mana
  prep.damage.elim withMana (fun mark => withMana.addMarkReserve mark.object mark.amount)

theorem Preparation.restore_cursor (prep : Preparation) (s : State) :
    (prep.restore s).cursor = s.cursor := by
  unfold restore
  split <;> cases prep.damage <;> rfl

theorem State.addManaReserve_assoc (s : State) (x y : PlayerMana) :
    (s.addManaReserve x).addManaReserve y = s.addManaReserve (x.plus y) := by
  simp [State.addManaReserve, PlayerMana.plus_assoc]

theorem State.addManaReserve_empty (s : State) : s.addManaReserve .empty = s := by
  simp [State.addManaReserve, PlayerMana.plus_empty]

private theorem mapMarks_add (marks : List DamageMark) (id : ObjectId) (x y : Nat) :
    ((marks.map fun mark => if mark.object = id then { mark with amount := mark.amount + x }
        else mark).map fun mark => if mark.object = id then { mark with amount := mark.amount + y }
        else mark) =
      (marks.map fun mark => if mark.object = id then { mark with amount := mark.amount + (x + y) }
        else mark) := by
  simp only [List.map_map, Function.comp_def]
  congr 1
  funext mark
  by_cases h : mark.object = id <;> simp [h, Nat.add_assoc]

theorem State.addMarkReserve_assoc (s : State) (id : ObjectId) (x y : Nat) :
    (s.addMarkReserve id x).addMarkReserve id y = s.addMarkReserve id (x + y) := by
  unfold State.addMarkReserve
  rw [mapMarks_add]

theorem State.addMarkReserve_zero (s : State) (id : ObjectId) : s.addMarkReserve id 0 = s := by
  have identity : (s.damage.map fun mark =>
      if mark.object = id then { mark with amount := mark.amount + 0 } else mark) = s.damage := by
    conv => rhs; rw [← List.map_id s.damage]
    congr 1
    funext mark
    simp
  unfold addMarkReserve
  rw [identity]

theorem State.prepare_addMana (s : State) (action : Action) (extra : PlayerMana)
    (affordable : action.paymentDemand.Within s.mana) :
    (s.addManaReserve extra).prepare action =
      { s.prepare action with mana := (s.prepare action).mana.plus extra } := by
  have wider := PlayerMana.within_plus s.mana extra action.paymentDemand affordable
  have mark : (s.addManaReserve extra).markReserve = s.markReserve := rfl
  simp only [prepare, mark]
  simp [addManaReserve, PlayerMana.cap_of_within _ _ affordable,
    PlayerMana.cap_of_within _ _ wider, PlayerMana.subtract_plus _ _ _ affordable]

theorem Preparation.restore_addMana (prep : Preparation) (s : State) (extra : PlayerMana)
    (notEnded : s.cursor ≠ .stepEnded) :
    ({ prep with mana := prep.mana.plus extra } : Preparation).restore s =
      (prep.restore s).addManaReserve extra := by
  cases hint : prep.damage <;>
    simp [restore, hint, notEnded, State.addManaReserve, State.addMarkReserve, PlayerMana.plus_assoc]

theorem State.prepare_addMark (s : State) (action : Action) (id : ObjectId) (amount extra : Nat)
    (marks : s.damage = [⟨id, amount⟩]) (positive : 0 < amount)
    (protectedMark : s.indestructible id = true) :
    let prep := s.prepare action
    (s.addMarkReserve id extra).prepare action =
      { prep with damage := some ⟨id, amount - 1 + extra⟩ } := by
  have protectedShift : (s.addMarkReserve id extra).indestructible id = true := protectedMark
  have mark : s.markReserve = some ⟨id, amount - 1⟩ := by
    simp [markReserve, marks, positive, protectedMark]
  have shifted : (s.addMarkReserve id extra).markReserve = some ⟨id, amount - 1 + extra⟩ := by
    have positiveShift : 0 < amount + extra := by omega
    have shape : (s.addMarkReserve id extra).damage = [⟨id, amount + extra⟩] := by
      simp [addMarkReserve, marks]
    simp [markReserve, shape, protectedShift, positiveShift,
      show amount + extra - 1 = amount - 1 + extra by omega]
  simp only [prepare, mark, shifted]
  rfl

theorem State.prepare_mark (s : State) (action : Action) (id : ObjectId) (amount : Nat)
    (marks : s.damage = [⟨id, amount⟩]) (positive : 0 < amount)
    (protectedMark : s.indestructible id = true) :
    (s.prepare action).damage = some ⟨id, amount - 1⟩ := by
  simp [prepare, markReserve, marks, positive, protectedMark]

theorem Preparation.restore_addMark (prep : Preparation) (s : State) (id : ObjectId)
    (amount extra : Nat) (mark : prep.damage = some ⟨id, amount⟩) :
    ({ prep with damage := some ⟨id, amount + extra⟩ } : Preparation).restore s =
      (prep.restore s).addMarkReserve id extra := by
  simp [restore, mark, State.addMarkReserve_assoc]

end Mtg.Combo
