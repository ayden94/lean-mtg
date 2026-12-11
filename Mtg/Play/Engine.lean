import Mtg.Play.Actions
import Mtg.Play.Automatic

namespace Mtg.Play

inductive RunStatus where
  | inputRequired | choiceRequired | gameOver | suspended
deriving DecidableEq, Repr

def statusFor : Cursor → RunStatus
  | .priority .. => .inputRequired
  | .chooseCast .. | .chooseDiscard .. => .choiceRequired
  | .gameOver _ => .gameOver
  | .beginStep | .checkSba .. | .resolveTop | .finishCleanup => .suspended

structure RunResult where
  state : PlayState
  events : List TraceEvent
  status : RunStatus
deriving DecidableEq, Repr

/-- M1 zone moves construct preservation proofs. At the M2 boundary we also
check the extended snapshot invariant; an invalid candidate is not emitted. -/
def validateTick (tick : Tick) : Except PlayError { result : Tick // result.state.WellFormed } :=
  if valid : tick.state.WellFormed then .ok ⟨tick, valid⟩ else .error .invalidTransition

private def applyAction (state : PlayState) : PlayAction → Except PlayError Tick
  | .pass player => passPriority state player
  | .playLand player source => playLand state player source
  | .activateMana player source => activateMana state player source
  | .requestCast player source => requestCast state player source
  | .commitCast player target payment => commitCast state player target payment
  | .cancelCast player => cancelCast state player
  | .discard player cards => discardForCleanup state player cards

private def advanceFrom (state : PlayState) : Nat → Except PlayError RunResult
  | 0 => .ok ⟨state, [], statusFor state.cursor⟩
  | fuel + 1 =>
    if state.cursor.isAutomatic then do
      let tick ← automaticTick state
      let checked ← validateTick tick
      let rest ← advanceFrom checked.val.state fuel
      return { rest with events := checked.val.events ++ rest.events }
    else .ok ⟨state, [], statusFor state.cursor⟩

/-- `fuel` bounds automatic ticks, not game turns. An exhausted automatic
cursor is suspended, with the original snapshot sufficient for resumption. -/
def advance (state : PlayState) (fuel : Nat) : Except PlayError RunResult :=
  if state.WellFormed then advanceFrom state fuel else .error .invalidState

def perform (state : PlayState) (action : PlayAction) (fuel : Nat) :
    Except PlayError RunResult :=
  if state.WellFormed then do
    let tick ← applyAction state action
    let checked ← validateTick tick
    let rest ← advanceFrom checked.val.state fuel
    return { rest with events := checked.val.events ++ rest.events }
  else .error .invalidState

theorem advance_zero (state : PlayState) (valid : state.WellFormed) :
    advance state 0 = .ok ⟨state, [], statusFor state.cursor⟩ := by
  simp [advance, valid, advanceFrom]

end Mtg.Play
