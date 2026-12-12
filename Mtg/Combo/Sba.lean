import Mtg.Combo.Stack

namespace Mtg.Combo
open Mtg.Play (lossOutcome)

inductive Sba where
  | move (object : ObjectId) (controller : PlayerId) (cause : MoveCause)
  | cancelCounters (object : ObjectId) (amount : Nat)
  | ceaseToken (object : ObjectId)
deriving DecidableEq, Repr

def Sba.object : Sba → ObjectId
  | .move id .. | .cancelCounters id _ | .ceaseToken id => id

def collectSba (s : State) : List Sba :=
  s.game.objects.flatMap fun object => Id.run do
    let some profile := s.profile object.card.definitionId | return []
    let some controller := object.controller |
      return if profile.token then [.ceaseToken object.id] else []
    if object.zone ≠ .battlefield then return []
    let plus := GameObject.counterAmount object .plusOne
    let minus := GameObject.counterAmount object .minusOne
    if let some base := profile.baseToughness then
      let toughness := base + Int.ofNat plus - Int.ofNat minus
      if toughness ≤ 0 then return [.move object.id controller .stateBased]
      if !profile.indestructible && decide (Int.ofNat (s.marked object.id) ≥ toughness) then
        return [.move object.id controller .destroy]
    if let some enchanted := profile.enchanted then
      if !s.creature enchanted then return [.move object.id controller .stateBased]
    let paired := min plus minus
    return if paired = 0 then [] else [.cancelCounters object.id paired]

private def commitSba (before : State) (current : State) (action : Sba) :
    Except Error (State × List Trace) := do
  match action with
  | .move object controller cause =>
    let applied ← commitEvent current (.move object .ownerGraveyard controller cause)
    let (registered, traces) := registerTriggers before applied
    return (registered, .committed applied.event applied.movement :: traces)
  | .cancelCounters object amount =>
    let plus ← commitEvent current (.counters object .plusOne amount true)
    let minus ← commitEvent plus.state (.counters object .minusOne amount true)
    return (minus.state, [.committed plus.event none, .committed minus.event none])
  | .ceaseToken id =>
    let wiped := current.forgetPermanent id
    let objects := current.game.objects.filter fun object => decide (object.id ≠ id)
    return ({ wiped with game := { wiped.game with objects } }, [])

def settle (s : State) (next : Continuation) : Except Error (State × List Trace) := do
  let actions := collectSba s
  let graveyardOwners := actions.filterMap fun action =>
    match action with
    | .move id .. => (s.game.findObject id).map fun object => object.card.owner
    | _ => none
  -- The owner must choose an order for simultaneous cards entering the same graveyard.
  unless graveyardOwners.Nodup do throw .invalidTransition
  let (updated, traces) ← actions.foldlM (fun (current, accumulated) action => do
    let (changed, events) ← commitSba s current action
    return (changed, accumulated ++ events)) (s, [])
  let sbaTrace := if actions.isEmpty then [] else .stateBased (actions.map Sba.object) :: traces
  if let some outcome := lossOutcome s.game.life none then
    return ({ updated with cursor := .gameOver outcome, waiting := [] },
      sbaTrace ++ [.gameEnded outcome])
  if !actions.isEmpty then
    return ({ updated with cursor := .automatic next }, sbaTrace)
  let (actor, pending) := nextTriggerGroup s
  match pending with
  | [] => return ({ s with cursor := .priority next.priority next.passed }, [.priority next.priority])
  | [frame] => return pushFrames s next actor [frame]
  | _ =>
    let input := Input.orderTriggers actor pending.length
    return ({ s with cursor := .choose input next }, [.choice input])

end Mtg.Combo
