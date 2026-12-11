import Mtg.Model.State

namespace Mtg.Play

inductive Step where
  | untap | upkeep | draw | precombatMain | beginningCombat
  | declareAttackers | endCombat | postcombatMain | endStep | cleanup
deriving DecidableEq, Repr

def Step.isMain : Step → Bool
  | .precombatMain | .postcombatMain => true
  | _ => false

def Step.hasPriority : Step → Bool
  | .untap | .cleanup => false
  | _ => true

structure Turn where
  number : Nat
  active : PlayerId
  step : Step
  landPlayed : Bool
deriving DecidableEq, Repr

/-- CR 103.8a, 500–514; declare blockers and damage are skipped in M2's
empty-combat subset (CR 508.8). The first turn skips the entire draw step. -/
def Turn.advance (turn : Turn) : Turn :=
  match turn.step with
  | .untap => { turn with step := .upkeep }
  | .upkeep => { turn with step := if turn.number = 1 then .precombatMain else .draw }
  | .draw => { turn with step := .precombatMain }
  | .precombatMain => { turn with step := .beginningCombat }
  | .beginningCombat => { turn with step := .declareAttackers }
  | .declareAttackers => { turn with step := .endCombat }
  | .endCombat => { turn with step := .postcombatMain }
  | .postcombatMain => { turn with step := .endStep }
  | .endStep => { turn with step := .cleanup }
  | .cleanup => ⟨turn.number + 1, turn.active.other, .untap, false⟩

inductive Outcome where
  | winner (player : PlayerId)
  | draw
deriving DecidableEq, Repr

/-- No priority is granted during an automatic step or pending choice.
`passed` means the other player passed immediately before this priority. -/
inductive Cursor where
  | beginStep
  | checkSba (player : PlayerId) (passed : Bool)
  | priority (player : PlayerId) (passed : Bool)
  | resolveTop
  | chooseCast (player : PlayerId) (source : ObjectId) (passed : Bool)
  | chooseDiscard (player : PlayerId) (count : Nat)
  | finishCleanup
  | gameOver (outcome : Outcome)
deriving DecidableEq, Repr

def Cursor.isAutomatic : Cursor → Bool
  | .beginStep | .checkSba .. | .resolveTop | .finishCleanup => true
  | .priority .. | .chooseCast .. | .chooseDiscard .. | .gameOver _ => false

inductive PassDecision where
  | handOff (player : PlayerId)
  | resolve
  | advance
deriving DecidableEq, Repr

/-- CR 117.3d and 117.4, for two players only. -/
def decidePass (holder : PlayerId) (passed : Bool) (stackEmpty : Bool) : PassDecision :=
  if !passed then .handOff holder.other
  else if stackEmpty then .advance
  else .resolve

def playerLoses (life : LifeState) (failedDraw : Option PlayerId) (player : PlayerId) : Bool :=
  decide (life.life player ≤ 0) || decide (failedDraw = some player)

/-- Determine all supported SBAs from the same state before choosing a result
(CR 704.3, 704.5a–b, 104.4a). -/
def lossOutcome (life : LifeState) (failedDraw : Option PlayerId) : Option Outcome :=
  match playerLoses life failedDraw .p1, playerLoses life failedDraw .p2 with
  | true, true => some .draw
  | true, false => some (.winner .p2)
  | false, true => some (.winner .p1)
  | false, false => none

end Mtg.Play
