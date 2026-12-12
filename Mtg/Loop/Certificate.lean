import Mtg.Loop.Growth

namespace Mtg.Loop
open Mtg.Combo

inductive Recurrence where
  | exact
  | additive (growth : Growth)
  deriving DecidableEq, Repr

def Recurrence.jump (kind : Recurrence) (s : State) (times : Nat) : State :=
  match kind with
  | .exact => s
  | .additive growth => growth.shift s times

structure Certificate (s : State) (fuel : Nat) (actions : List Action) where
  recurrence : Recurrence
  first : Replay
  sound : ∀ times, repeatState s fuel actions times = .ok (recurrence.jump s times)

private def growthCandidate (before after : State) : Option Growth :=
  let delta := after.mana.subtract before.mana
  let mana := Growth.mana delta
  if delta ≠ .empty && mana.shift before 1 = after then some mana
  else match before.damage, after.damage with
    | [old], [new] =>
      let damage := Growth.damage old.object (new.amount - old.amount)
      if old.amount < new.amount && damage.shift before 1 = after then some damage else none
    | _, _ => none

def certify (s : State) (fuel : Nat) (actions : List Action) :
    Except Stop (Certificate s fuel actions) :=
  if !s.valid then .error .invalidInitialState
  else if actions.isEmpty then .error .emptySegment
  else match executed : replay s fuel actions with
    | .error reason => .error reason
    | .ok first =>
      if exactState : first.state = s then
        .ok ⟨.exact, first, fun n => exact_repetition s fuel actions (by
          simp [replayState, executed, Except.map, exactState]) n⟩
      else match growthCandidate s first.state with
        | none => .error .noInvariant
        | some growth =>
          match verifyGrowth growth s fuel actions with
          | .error reason => .error reason
          | .ok evidence =>
            if returns : evidence.observed.state = growth.shift s 1 then
              .ok ⟨.additive growth, evidence.observed,
                growing_from_start growth s fuel actions evidence returns⟩
            else .error .noInvariant

theorem certified_jump (s : State) (fuel : Nat) (actions : List Action)
    (certificate : Certificate s fuel actions) (times : Nat) :
    repeatState s fuel actions times = .ok (certificate.recurrence.jump s times) :=
  certificate.sound times

end Mtg.Loop
