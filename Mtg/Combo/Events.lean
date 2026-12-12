import Mtg.Combo.Primitive

namespace Mtg.Combo
open Mtg.Play (Outcome)

inductive Trace where
  | proposed (event : Event)
  | replaced (rule : RuleRef) (before after : Event)
  | committed (event : Event) (movement : Option MoveEvent)
  | triggered (frame : Frame)
  | putOnStack (frame : Frame)
  | activated (frame : Frame)
  | manaAbility (frame : Frame)
  | resolved (frame : Frame)
  | illegalTarget (frame : Frame)
  | passed (player : PlayerId)
  | priority (player : PlayerId)
  | choice (input : Input)
  | stateBased (objects : List ObjectId)
  | stepEnded
  | gameEnded (outcome : Outcome)
deriving DecidableEq, Repr

def Trace.rules : Trace → List String
  | .proposed _ => ["614.1", "615.1"]
  | .replaced .. => ["614.5", "614.6", "615.1", "616.1"]
  | .committed event _ => match event with
    | .life .. => ["119"]
    | .mana .. => ["106.4", "605.3b"]
    | .tapped .. => ["701.26"]
    | .move _ _ _ cause => ["400.7"] ++ (match cause with
      | .sacrifice => ["701.21"]
      | .destroy => ["701.8"]
      | .stateBased => ["704.5"]
      | .effect => [])
    | .token .. => ["111", "701.7"]
    | .counters .. => ["122"]
    | .damage .. => ["120.3", "120.4"]
    | .none => ["614.6"]
  | .triggered frame => ["603.2", "603.3a", "603.6"] ++
    (if frame.context.death.isSome then ["400.7e", "603.6c"] else [])
  | .putOnStack frame => match frame.origin with
    | .activated .. => ["602.2a"]
    | .triggered .. => ["603.3", "603.3b"]
  | .activated _ => ["602.2a", "602.2b"]
  | .manaAbility _ => ["605.1a", "605.3b"]
  | .resolved _ => ["117.4", "608.2c"]
  | .illegalTarget _ => ["608.2b"]
  | .passed _ => ["117.3d", "117.4"]
  | .priority _ => ["117.3", "117.5"]
  | .choice (.replacement ..) => ["616.1"]
  | .choice (.orderTriggers ..) => ["101.4", "603.3b"]
  | .choice (.optional ..) => ["608.2d"]
  | .stateBased _ => ["704.3", "704.5"]
  | .stepEnded => ["106.4", "500.2"]
  | .gameEnded _ => ["104.3b", "104.4a"]

private def replacementResult (s : State) (controller : PlayerId) (profile : Profile)
    (rule : Replacement) (event : Event) : Option Event :=
  match rule, event with
  | .increaseTappedMana copies, .mana player kind amount (some id) =>
    if player = controller ∧ 0 < copies ∧ 0 < amount then
      some (.mana player kind (amount * (copies + 1)) (some id))
    else none
  | .fewerCreatureCounters kind reduction, .counters id added amount false =>
    if kind ≠ added ∨ amount = 0 ∨ reduction = 0 then none else do
      let (object, target) ← s.permanent id
      if object.controller = some controller ∧ .creature ∈ target.kinds then
        some (.counters id added (amount - reduction) false)
      else none
  | .redirectControllerDamageToEnchanted, .damage source (.player player) amount =>
    if player ≠ controller ∨ amount = 0 then none else do
      let id ← profile.enchanted
      if s.creature id then some (.damage source (.permanent id) amount) else none
  | .preventDamageToController, .damage _ (.player player) amount =>
    if player = controller ∧ 0 < amount then some .none else none
  | _, _ => none

def applicableReplacements (s : State) (event : Event) (applied : List RuleRef) :
    List (RuleRef × Event) :=
  (s.game.objectsIn .battlefield).flatMap fun source =>
    match source.controller, s.profile source.card.definitionId with
    | some controller, some profile =>
      profile.replacements.zipIdx.filterMap fun (rule, index) =>
        let ref : RuleRef := ⟨source.id, index⟩
        if ref ∈ applied then none else
          (replacementResult s controller profile rule event).map fun next => (ref, next)
    | _, _ => []

def applyReplacement (s : State) (next : Continuation) (event : Event) (applied : List RuleRef)
    (chosen : RuleRef × Event) : State × Trace :=
  let (ref, result) := chosen
  let cursor := Cursor.automatic { next with tasks := .propose result (ref :: applied) :: next.tasks }
  ({ s with cursor }, .replaced ref event result)

private def matchesTrigger (source : GameObject) (pattern : TriggerPattern)
    (applied : Applied) (fresh : Option ObjectId) : Bool :=
  match pattern, applied.event with
  | .damageToSource, .damage _ (.permanent id) amount =>
    decide (id = source.id ∧ 0 < amount)
  | .sourceDies, .move id .ownerGraveyard _ _ =>
    decide (id = source.id ∧ source.zone = .battlefield)
  | .otherCreatureEnters, _ =>
    fresh.any fun id => decide (id ≠ source.id) && applied.state.creature id
  | _, _ => false

/-- Only supported zone and damage event patterns are registered. A dies
trigger uses the pre-event source; creature entry uses the post-event board. -/
def registerTriggers (before : State) (applied : Applied) : State × List Trace :=
  let fresh : Option ObjectId := match applied.event, applied.movement with
    | .token .., _ => some ⟨before.game.nextObjectId⟩
    | .move _ .battlefield .., some move => some move.newId
    | _, _ => none
  let (lookup, zone) := match fresh with
    | some _ => (applied.state, applied.state.game.objectsIn .battlefield)
    | none => (before, before.game.objectsIn .battlefield)
  let frames := zone.flatMap fun source =>
    match source.controller, lookup.profile source.card.definitionId with
    | some controller, some profile =>
      profile.triggered.zipIdx.filterMap fun (ability, index) =>
        if matchesTrigger source ability.event applied fresh then
          let amount := match applied.event with | .damage _ _ value => value | _ => 0
          let death := if ability.event = .sourceDies then
            applied.movement.map fun move => ⟨move.newId, move.cardId, source.counters⟩
            else none
          some (⟨.triggered profile.definitionId index,
            ⟨source.id, controller, none, amount, death⟩⟩ : Frame)
        else none
    | _, _ => []
  ({ applied.state with waiting := applied.state.waiting ++ frames }, frames.map Trace.triggered)

def processEvent (s : State) (next : Continuation) (event : Event) (applied : List RuleRef) :
    Except Error (State × List Trace) := do
  let initial := if applied.isEmpty then [.proposed event] else []
  match applicableReplacements s event applied with
  | [] =>
    let committed ← commitEvent s event
    let (registered, triggers) := registerTriggers s committed
    return ({ registered with cursor := .automatic next },
      initial ++ [.committed committed.event committed.movement] ++ triggers)
  | [choice] =>
    let (changed, trace) := applyReplacement s next event applied choice
    return (changed, initial ++ [trace])
  | choices =>
    let some actor := event.affected s | throw .invalidTransition
    let input := Input.replacement actor (choices.map Prod.fst)
    let continuation := { next with tasks := .propose event applied :: next.tasks }
    return ({ s with cursor := .choose input continuation }, initial ++ [.choice input])

end Mtg.Combo
