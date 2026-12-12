import Mtg.Combo.Engine

namespace Mtg.Loop
open Mtg.Combo

inductive Stop where
  | invalidInitialState
  | emptySegment
  | actionBudget
  | automaticBudget
  | pendingChoice
  | noPriority
  | illegalAction (reason : Error)
  | noInvariant
  | notShortcuttable
  | invalidResponse
  deriving DecidableEq, Repr

structure Decision where
  actor : PlayerId
  action : Action
  deriving DecidableEq, Repr

structure Replay where
  state : State
  decisions : List Decision
  events : List Trace
  deriving DecidableEq, Repr

def priorityHolder : Cursor → Option PlayerId
  | .priority player _ => some player
  | _ => none

private def isPriorityAction : Action → Bool
  | .activate .. | .pass _ => true
  | _ => false

structure StepWitness (s : State) (action : Action) (fuel : Nat)
    (d : Decision) (r : Result) : Prop where
  input : ∃ player passed, s.cursor = .priority player passed ∧ d = ⟨player, action⟩
  legalKind : isPriorityAction action = true
  acted : act s action fuel = .ok r
  output : ∃ player passed, r.state.cursor = .priority player passed

def replayStep (s : State) (action : Action) (fuel : Nat) : Except Stop (Decision × Result) :=
  match priorityHolder s.cursor with
  | none => .error .noPriority
  | some player =>
    if !isPriorityAction action then .error .notShortcuttable
    else match act s action fuel with
      | .error error => .error (.illegalAction error)
      | .ok result => match result.state.cursor with
        | .priority .. => .ok (⟨player, action⟩, result)
        | .automatic _ => .error .automaticBudget
        | .choose .. => .error .pendingChoice
        | .stepEnded | .gameOver _ => .error .noPriority

theorem replayStep_witness (s : State) (action : Action) (fuel : Nat) (d : Decision) (r : Result)
    (ran : replayStep s action fuel = .ok (d, r)) : StepWitness s action fuel d r := by
  cases hs : s.cursor <;> simp only [replayStep, hs, priorityHolder] at ran <;> try contradiction
  case priority player passed =>
    cases ha : isPriorityAction action <;> simp [ha] at ran
    cases hr : act s action fuel <;> simp [hr] at ran
    case ok result =>
      cases hc : result.state.cursor <;> simp [hc] at ran
      case priority player' passed' =>
        obtain ⟨hd, hr'⟩ := ran
        subst d
        subst r
        exact ⟨⟨player, passed, hs, rfl⟩, ha, hr, ⟨player', passed', hc⟩⟩

theorem replayStep_of_witness (s : State) (action : Action) (fuel : Nat) (d : Decision)
    (r : Result) (w : StepWitness s action fuel d r) : replayStep s action fuel = .ok (d, r) := by
  obtain ⟨player, passed, atInput, hd⟩ := w.input
  obtain ⟨_, _, atOutput⟩ := w.output
  simp [replayStep, priorityHolder, atInput, w.legalKind, w.acted, atOutput, hd]

def replay (s : State) (fuel : Nat) : List Action → Except Stop Replay
  | [] => .ok ⟨s, [], []⟩
  | action :: rest =>
    match replayStep s action fuel with
    | .error reason => .error reason
    | .ok (decision, result) =>
      match replay result.state fuel rest with
      | .error reason => .error reason
      | .ok tail => .ok ⟨tail.state, decision :: tail.decisions, result.events ++ tail.events⟩

def replayState (s : State) (fuel : Nat) (actions : List Action) : Except Stop State :=
  (replay s fuel actions).map Replay.state

def repeatState (s : State) (fuel : Nat) (actions : List Action) : Nat → Except Stop State
  | 0 => .ok s
  | n + 1 =>
    match replayState s fuel actions with
    | .error reason => .error reason
    | .ok next => repeatState next fuel actions n

theorem exact_repetition (s : State) (fuel : Nat) (actions : List Action)
    (closed : replayState s fuel actions = .ok s) (times : Nat) :
    repeatState s fuel actions times = .ok s := by
  induction times with
  | zero => rfl
  | succ times ih => simp [repeatState, closed, ih]

end Mtg.Loop
