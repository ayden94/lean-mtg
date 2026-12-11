import Mtg.Play.Engine

namespace Mtg.Play

theorem firstTurnUpkeep_skipsDraw (turn : Turn)
    (step : turn.step = .upkeep) (first : turn.number = 1) :
    turn.advance.step = .precombatMain := by
  simp [Turn.advance, step, first]

theorem cleanup_advancesTurn (turn : Turn) (step : turn.step = .cleanup) :
    turn.advance = ⟨turn.number + 1, turn.active.other, .untap, false⟩ := by
  simp [Turn.advance, step]

theorem firstPass_handsOff (state : PlayState) (actor : PlayerId)
    (priority : state.cursor = .priority actor false) :
    passPriority state actor =
      .ok ⟨{ state with cursor := .checkSba actor.other true }, [.priorityPassed actor]⟩ := by
  simp [passPriority, expectPriority, priority, decidePass] <;> rfl

theorem secondPass_nonempty_resolves (state : PlayState) (actor : PlayerId)
    (priority : state.cursor = .priority actor true) (nonempty : state.stack.isEmpty = false) :
    passPriority state actor =
      .ok ⟨{ state with cursor := .resolveTop }, [.priorityPassed actor]⟩ := by
  simp [passPriority, expectPriority, priority, decidePass, nonempty] <;> rfl

theorem secondPass_empty_advances (state : PlayState) (actor : PlayerId)
    (priority : state.cursor = .priority actor true) (empty : state.stack.isEmpty = true) :
    passPriority state actor =
      .ok { endStep state with events := .priorityPassed actor :: (endStep state).events } := by
  simp [passPriority, expectPriority, priority, decidePass, empty] <;> rfl

theorem lossOutcome_bothLose (life : LifeState) (failedDraw : Option PlayerId)
    (one : playerLoses life failedDraw .p1 = true)
    (two : playerLoses life failedDraw .p2 = true) :
    lossOutcome life failedDraw = some .draw := by
  simp [lossOutcome, one, two]

theorem lossOutcome_neitherLoses (life : LifeState) (failedDraw : Option PlayerId)
    (one : playerLoses life failedDraw .p1 = false)
    (two : playerLoses life failedDraw .p2 = false) :
    lossOutcome life failedDraw = none := by
  simp [lossOutcome, one, two]

theorem sba_lossStopsPriority (state : PlayState) (player : PlayerId) (passed : Bool)
    (outcome : Outcome) (loss : state.outcome = some outcome) :
    (checkSba state player passed).state.cursor = .gameOver outcome := by
  simp [checkSba, loss]

theorem sba_liveGrantsPriority (state : PlayState) (player : PlayerId) (passed : Bool)
    (live : state.outcome = none) :
    (checkSba state player passed).state.cursor = .priority player passed := by
  simp [checkSba, live]

theorem ManaCost.exactPayment {cost : ManaCost} {pool payment : ManaPool}
    (accepted : cost.Accepts pool payment) :
    payment.total = cost.required.total + cost.generic :=
  accepted.2.2

theorem ManaPool.subtract_conservesTotal {pool payment : ManaPool}
    (available : payment.Within pool) :
    (pool.subtract payment).total + payment.total = pool.total := by
  rcases available with ⟨white, blue, black, red, green, colorless⟩
  simp [ManaPool.subtract, ManaPool.total]
  omega

theorem automaticStatus_isSuspended (cursor : Cursor) (automatic : cursor.isAutomatic = true) :
    statusFor cursor = .suspended := by
  cases cursor <;> simp [Cursor.isAutomatic, statusFor] at *

theorem advance_zero_automaticSuspends (state : PlayState)
    (valid : state.WellFormed) (automatic : state.cursor.isAutomatic = true) :
    advance state 0 = .ok ⟨state, [], .suspended⟩ := by
  rw [advance_zero state valid, automaticStatus_isSuspended state.cursor automatic]

end Mtg.Play
