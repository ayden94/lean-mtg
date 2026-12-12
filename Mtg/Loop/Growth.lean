import Mtg.Loop.Replay

namespace Mtg.Loop
open Mtg.Combo
open Mtg.Play (PlayerMana)

inductive Growth where
  | mana (delta : PlayerMana)
  | damage (object : ObjectId) (delta : Nat)
  deriving DecidableEq, Repr

def Growth.shift (growth : Growth) (s : State) (rounds : Nat) : State :=
  match growth with
  | .mana delta => s.addManaReserve (delta.scale rounds)
  | .damage id delta => s.addMarkReserve id (delta * rounds)

theorem Growth.shift_cursor (growth : Growth) (s : State) (n : Nat) :
    (growth.shift s n).cursor = s.cursor := by
  cases growth <;> rfl

theorem Growth.shift_zero (growth : Growth) (s : State) : growth.shift s 0 = s := by
  cases growth <;> simp [shift, PlayerMana.scale_zero, State.addManaReserve_empty,
    State.addMarkReserve_zero]

theorem Growth.shift_add (growth : Growth) (s : State) (x y : Nat) :
    growth.shift (growth.shift s x) y = growth.shift s (x + y) := by
  cases growth <;> simp [shift, State.addManaReserve_assoc, PlayerMana.scale_add,
    State.addMarkReserve_assoc, Nat.mul_add]

private def markGuard (s : State) (id : ObjectId) : Prop :=
  match s.damage with
  | [mark] => mark.object = id ∧ 0 < mark.amount ∧ s.indestructible id = true
  | _ => False

def Growth.Guard (growth : Growth) (s : State) (action : Action) : Prop :=
  match growth with
  | .mana _ => action.paymentDemand.Within s.mana
  | .damage id _ => markGuard s id

instance (growth : Growth) (s : State) (action : Action) : Decidable (growth.Guard s action) := by
  cases growth with
  | mana => unfold Growth.Guard; infer_instance
  | damage id amount =>
    change Decidable (markGuard s id)
    unfold markGuard
    cases s.damage with
    | nil => infer_instance
    | cons head rest => cases rest <;> infer_instance

private theorem Growth.damageGuard (id : ObjectId) (delta : Nat) (s : State) (action : Action)
    (guard : (Growth.damage id delta).Guard s action) :
    ∃ amount, s.damage = [⟨id, amount⟩] ∧ 0 < amount ∧ s.indestructible id = true := by
  change markGuard s id at guard
  cases h : s.damage with
  | nil => simp [markGuard, h] at guard
  | cons head rest =>
    cases rest with
    | cons next rest => simp [markGuard, h] at guard
    | nil =>
      rcases head with ⟨object, amount⟩
      simp only [markGuard, h] at guard
      rcases guard with ⟨rfl, positive, protectedMark⟩
      exact ⟨amount, rfl, positive, protectedMark⟩

private theorem Growth.step_lift (growth : Growth) (s : State) (action : Action) (fuel : Nat)
    (d : Decision) (r : Result) (ran : replayStep s action fuel = .ok (d, r))
    (guard : growth.Guard s action) (n : Nat) :
    replayStep (growth.shift s n) action fuel =
      .ok (d, { r with state := growth.shift r.state n }) := by
  have w := replayStep_witness _ _ _ _ _ ran
  obtain ⟨actor, passed, begin, hd⟩ := w.input
  obtain ⟨holder, wasPassed, finish⟩ := w.output
  refine replayStep_of_witness _ _ _ _ _ ⟨
    ⟨actor, passed, (growth.shift_cursor s n).trans begin, hd⟩, w.legalKind, ?_,
    ⟨holder, wasPassed, (growth.shift_cursor r.state n).trans finish⟩⟩
  cases growth with
  | mana delta =>
    have live : r.state.cursor ≠ .stepEnded := by simp [finish]
    exact act_addManaReserve _ _ _ _ _ _ begin guard w.acted live (delta.scale n)
  | damage id delta =>
    obtain ⟨amount, marks, positive, protectedMark⟩ := Growth.damageGuard _ _ _ _ guard
    exact act_addMarkReserve _ _ _ _ _ _ begin id amount (delta * n) marks positive
      protectedMark w.acted

structure Lifted (growth : Growth) (s : State) (fuel : Nat) (actions : List Action) where
  observed : Replay
  law : ∀ n, replay (growth.shift s n) fuel actions =
    .ok { observed with state := growth.shift observed.state n }

/-- Check every relevant resource guard of the real replay, not sampled
iterations. The resulting law is universally quantified over the offset. -/
def verifyGrowth (growth : Growth) (s : State) (fuel : Nat) :
    (actions : List Action) → Except Stop (Lifted growth s fuel actions)
  | [] => .ok ⟨⟨s, [], []⟩, fun _ => rfl⟩
  | action :: rest =>
    match ran : replayStep s action fuel with
    | .error reason => .error reason
    | .ok (decision, result) =>
      if guard : growth.Guard s action then
        match verifyGrowth growth result.state fuel rest with
        | .error reason => .error reason
        | .ok tail =>
          .ok ⟨⟨tail.observed.state, decision :: tail.observed.decisions,
            result.events ++ tail.observed.events⟩, by
              intro n
              simp [replay, growth.step_lift _ _ _ _ _ ran guard n, tail.law n]⟩
      else .error .noInvariant

theorem growing_repetition (growth : Growth) (s : State) (fuel : Nat) (actions : List Action)
    (evidence : Lifted growth s fuel actions)
    (closed : evidence.observed.state = growth.shift s 1) (offset times : Nat) :
    repeatState (growth.shift s offset) fuel actions times =
      .ok (growth.shift s (offset + times)) := by
  induction times generalizing offset with
  | zero => rfl
  | succ times ih =>
    have next : replayState (growth.shift s offset) fuel actions =
        .ok (growth.shift s (1 + offset)) := by
      simp [replayState, evidence.law offset, Except.map, closed, growth.shift_add]
    rw [repeatState, next]
    change repeatState (growth.shift s (1 + offset)) fuel actions times = _
    rw [ih]
    congr 2
    omega

theorem growing_from_start (growth : Growth) (s : State) (fuel : Nat) (actions : List Action)
    (evidence : Lifted growth s fuel actions)
    (closed : evidence.observed.state = growth.shift s 1) (times : Nat) :
    repeatState s fuel actions times = .ok (growth.shift s times) := by
  simpa only [growth.shift_zero, Nat.zero_add] using
    growing_repetition growth s fuel actions evidence closed 0 times

end Mtg.Loop
