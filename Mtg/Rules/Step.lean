import Mtg.Rules.Shuffle

namespace Mtg

inductive GameAction where
  | move (action : MoveAction)
  | shuffle (action : ShuffleAction)
deriving DecidableEq, Repr

inductive GameEvent where
  | moved (event : MoveEvent)
  | shuffled (event : ShuffleEvent)
deriving DecidableEq, Repr

inductive StepSpec : GameState → GameAction → GameState → GameEvent → Prop where
  | move {before action after event} (spec : MoveSpec before action after event) :
      StepSpec before (.move action) after (.moved event)
  | shuffle {before action after event} (spec : ShuffleSpec before action after event) :
      StepSpec before (.shuffle action) after (.shuffled event)

structure StepResult (before : GameState) (action : GameAction) where
  after : GameState
  event : GameEvent
  spec : StepSpec before action after event

def step (state : GameState) (action : GameAction) :
    Except TransitionError (StepResult state action) :=
  match action with
  | .move move =>
    (applyMove state move).map fun result => ⟨result.after, .moved result.event, .move result.spec⟩
  | .shuffle shuffle =>
    (applyShuffle state shuffle).map fun result =>
      ⟨result.after, .shuffled result.event, .shuffle result.spec⟩

structure ReplayError where
  actionIndex : Nat
  reason : TransitionError
deriving DecidableEq, Repr

structure ReplayResult where
  state : GameState
  events : List GameEvent
deriving DecidableEq, Repr

private def replayFrom (index : Nat) (state : GameState) :
    List GameAction → Except ReplayError ReplayResult
  | [] =>
    if state.WellFormed then .ok ⟨state, []⟩
    else .error ⟨index, .invalidState⟩
  | action :: rest => do
    let result ← (step state action).mapError (fun reason => ⟨index, reason⟩)
    let replayed ← replayFrom (index + 1) result.after rest
    return ⟨replayed.state, result.event :: replayed.events⟩

def replay (state : GameState) (actions : List GameAction) :
    Except ReplayError ReplayResult :=
  replayFrom 0 state actions

end Mtg
