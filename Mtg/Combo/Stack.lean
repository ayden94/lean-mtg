import Mtg.Combo.Events

namespace Mtg.Combo
open Mtg.Play (ManaPool decidePass)

def Frame.targetRule (s : State) (frame : Frame) : Option TargetRule :=
  match frame.origin with
  | .activated definition index => do
    let profile ← s.profile definition
    return (← profile.activated[index]?).target
  | .triggered .. => some .none

private def activationCosts (ctx : Context) (cost : Cost) : List Task :=
  (if cost.tap then [.propose (.tapped ctx.source true)] else []) ++
  (cost.counters.toList.map fun (kind, amount) => .propose (.counters ctx.source kind amount false)) ++
  (if cost.sacrifice then [.propose (.move ctx.source .ownerGraveyard ctx.controller .sacrifice)] else [])

def activate (s : State) (actor : PlayerId) (source : ObjectId) (index : Nat)
    (target : Option ObjectId) (payment : ManaPool) : Except Error (State × List Trace) := do
  let .priority holder _ := s.cursor | throw .wrongCursor
  unless holder = actor do throw .wrongPlayer
  let some (object, profile) := s.permanent source | throw .illegalAbility
  unless object.controller = some actor do throw .illegalAbility
  let some ability := profile.activated[index]? | throw .illegalAbility
  unless ability.target.accepts s target do throw .illegalTarget
  let pool := s.mana.get actor
  unless ability.cost.mana.Accepts pool payment do throw .illegalCost
  let isCreature := decide (.creature ∈ profile.kinds)
  if ability.cost.tap && (decide (source ∈ s.tapped) ||
      (isCreature && decide (source ∈ s.summoningSick))) then
    throw .illegalCost
  let ctx : Context := ⟨source, actor, target, 0, none⟩
  let frame : Frame := ⟨.activated profile.definitionId index, ctx⟩
  let manaAbility := ability.isManaAbility
  let tail := if manaAbility then [.execute frame 0 ability.cost.tap] else []
  let next : Continuation := ⟨actor, false, activationCosts ctx ability.cost ++ tail⟩
  let stack := if manaAbility then s.stack else frame :: s.stack
  let events := if manaAbility then [.manaAbility frame] else [.activated frame, .putOnStack frame]
  return ({ s with stack, cursor := .automatic next, mana := s.mana.set actor (pool.subtract payment) },
    events)

def pass (s : State) (actor : PlayerId) : Except Error (State × List Trace) := do
  let .priority holder passed := s.cursor | throw .wrongCursor
  unless actor = holder do throw .wrongPlayer
  match decidePass actor passed s.stack.isEmpty with
  | .handOff next =>
    return ({ s with cursor := .automatic ⟨next, true, []⟩ }, [.passed actor])
  | .advance =>
    return ({ s with cursor := .stepEnded, mana := .empty }, [.passed actor, .stepEnded])
  | .resolve =>
    let frame :: rest := s.stack | throw .invalidTransition
    let some target := frame.targetRule s | throw .invalidTransition
    let legal := target.accepts s frame.context.target
    let tasks := if legal then [.execute frame 0] else []
    return ({ s with stack := rest, cursor := .automatic ⟨s.active, false, tasks⟩ },
      if legal then [.passed actor] else [.passed actor, .illegalTarget frame])

def pushFrames (s : State) (next : Continuation) (actor : PlayerId)
    (bottomToTop : List Frame) : State × List Trace :=
  ({ s with stack := bottomToTop.reverse ++ s.stack
            waiting := s.waiting.filter fun f => decide (f.context.controller ≠ actor)
            cursor := .automatic next },
    bottomToTop.map Trace.putOnStack)

def triggerGroup (s : State) (actor : PlayerId) : List Frame :=
  s.waiting.filter fun frame => decide (frame.context.controller = actor)

def nextTriggerGroup (s : State) : PlayerId × List Frame :=
  let active := triggerGroup s s.active
  if active.isEmpty then (s.active.other, triggerGroup s s.active.other)
  else (s.active, active)

def executeTask (s : State) (next : Continuation) (task : Task) :
    Except Error (State × List Trace) := do
  match task with
  | .propose event applied => processEvent s next event applied
  | .execute frame index tappedForMana =>
    let some effects := frame.instructions s | throw .invalidTransition
    let some instruction := effects[index]? |
      return ({ s with cursor := .automatic next }, [.resolved frame])
    let continuation := { next with tasks := .execute frame (index + 1) tappedForMana :: next.tasks }
    if !s.condition frame.context instruction.condition then
      return ({ s with cursor := .automatic continuation }, [])
    if instruction.optional then
      let input := Input.optional frame.context.controller frame index
      return ({ s with cursor := .choose input continuation }, [.choice input])
    let event := instruction.effect.propose frame.context tappedForMana
    let work := { continuation with tasks := .propose event :: continuation.tasks }
    return ({ s with cursor := .automatic work }, [])

def choose (s : State) (action : Action) : Except Error (State × List Trace) := do
  let .choose input next := s.cursor | throw .wrongCursor
  match input, action with
  | .replacement holder options, .chooseReplacement actor rule =>
    unless actor = holder do throw .wrongPlayer
    unless rule ∈ options do throw .invalidChoice
    let .propose event applied :: rest := next.tasks | throw .invalidTransition
    let some selected := (applicableReplacements s event applied).find? (fun r => r.1 == rule)
      | throw .invalidChoice
    let (changed, trace) := applyReplacement s { next with tasks := rest } event applied selected
    return (changed, [trace])
  | .orderTriggers holder count, .orderTriggers actor order =>
    unless actor = holder do throw .wrongPlayer
    let group := triggerGroup s holder
    unless order.Nodup ∧ order.length = count ∧ count = group.length do throw .invalidChoice
    let some frames := order.mapM (fun index => group[index]?) | throw .invalidChoice
    return pushFrames s next holder frames
  | .optional holder frame index, .chooseOptional actor take =>
    unless actor = holder do throw .wrongPlayer
    let some effects := frame.instructions s | throw .invalidTransition
    let some instruction := effects[index]? | throw .invalidTransition
    let work := if take then .propose (instruction.effect.propose frame.context false) :: next.tasks
      else next.tasks
    return ({ s with cursor := .automatic { next with tasks := work } }, [])
  | _, _ => throw .wrongCursor

end Mtg.Combo
