import Mtg.Play.State

namespace Mtg.Play

inductive TraceEvent where
  | stepBegan (turn : Nat) (step : Step)
  | stepEnded (step : Step)
  | manaEmptied (previous : PlayerMana)
  | untapped (objects : List ObjectId)
  | drewCard (player : PlayerId) (move : MoveEvent)
  | drawFailed (player : PlayerId)
  | priorityGranted (player : PlayerId) (passed : Bool)
  | priorityPassed (player : PlayerId)
  | landPlayed (player : PlayerId) (move : MoveEvent)
  | manaAdded (player : PlayerId) (source : ObjectId) (mana : ManaKind)
  | castChoiceRequested (player : PlayerId) (source : ObjectId)
  | castChoiceCancelled (player : PlayerId)
  | spellCast (player : PlayerId) (move : MoveEvent) (target : Option PlayerId) (payment : ManaPool)
  | lifeChanged (player : PlayerId) (effect : LifeEffect)
  | spellResolved (move : MoveEvent)
  | discardRequested (player : PlayerId) (count : Nat)
  | discarded (player : PlayerId) (move : MoveEvent)
  | sbaChecked (outcome : Option Outcome)
  | gameEnded (outcome : Outcome)
deriving DecidableEq, Repr

def TraceEvent.rules : TraceEvent → List String
  | .stepBegan turn step =>
    ["500.1", "117.2c"] ++ (match step with
      | .untap => ["502.3", "502.4"]
      | .upkeep => ["503.1"]
      | .draw => ["504.1", "504.2"]
      | .precombatMain => if turn = 1 then ["103.8a", "505.1"] else ["505.1"]
      | .beginningCombat => ["507.2"]
      | .declareAttackers => ["508.1", "508.8"]
      | .endCombat => ["511.1"]
      | .postcombatMain => ["505.1"]
      | .endStep => ["513.1"]
      | .cleanup => ["514.1", "514.3"])
  | .stepEnded _ => ["500.2", "500.3"]
  | .manaEmptied _ => ["106.4"]
  | .untapped _ => ["502.3"]
  | .drewCard .. => ["504.1", "400.7"]
  | .drawFailed _ => ["504.1", "704.5b"]
  | .priorityGranted .. => ["117.3", "117.5"]
  | .priorityPassed _ => ["117.3d", "117.4"]
  | .landPlayed .. => ["305.1", "305.2", "400.7"]
  | .manaAdded .. => ["117.1d", "605.3a", "605.3b", "106.4"]
  | .castChoiceRequested .. | .castChoiceCancelled _ => ["601.2c", "601.2h"]
  | .spellCast .. => ["107.4", "601.2", "601.2h", "601.2i", "400.7"]
  | .lifeChanged .. => ["608.2c", "704.4"]
  | .spellResolved _ => ["117.4", "608.2n", "400.7"]
  | .discardRequested .. => ["514.1"]
  | .discarded .. => ["514.1", "404.3", "400.7"]
  | .sbaChecked _ => ["117.5", "704.3", "704.5a", "704.5b"]
  | .gameEnded _ => ["104.3b", "104.3c", "104.4a"]

structure Tick where
  state : PlayState
  events : List TraceEvent
deriving DecidableEq, Repr

end Mtg.Play
