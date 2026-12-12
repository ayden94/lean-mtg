import Mtg.Combo.Sba
import Mtg.Combo.Reserve

namespace Mtg.Combo
open Mtg.Play (lossOutcome)

private def needsTarget : Effect → Bool
  | .tap .target | .untap .target | .move .target _ | .sacrifice .target
  | .destroy .target | .putCounters .target .. | .removeCounters .target ..
  | .damage (.permanent .target) _ | .repeatDamage (.permanent .target) => true
  | _ => false

private def conditionNeedsTarget : Condition → Bool
  | .onBattlefield .target | .isTapped .target | .hasCounters .target .. => true
  | _ => false

private def validProgram (s : State) (hasTarget : Bool) (damageTrigger : Bool)
    (program : List Instruction) : Bool :=
  !program.isEmpty && program.all fun instruction =>
    (hasTarget || (!needsTarget instruction.effect && !conditionNeedsTarget instruction.condition)) &&
    (match instruction.effect with
      | .createToken definition => (s.profile definition).any Profile.token
      | .repeatDamage _ => damageTrigger
      | _ => true)

private def validProfile (s : State) (profile : Profile) : Bool :=
  !profile.definitionId.isEmpty && !profile.kinds.isEmpty && decide profile.kinds.Nodup &&
  (decide (.creature ∈ profile.kinds) == profile.baseToughness.isSome) &&
  (!profile.enchanted.isSome || (!profile.token && decide (.enchantment ∈ profile.kinds))) &&
  (profile.replacements.all fun rule =>
    match rule with
    | .redirectControllerDamageToEnchanted => profile.enchanted.isSome
    | .increaseTappedMana copies | .fewerCreatureCounters _ copies => copies > 0
    | .preventDamageToController => true) &&
  (profile.activated.all fun ability =>
    (match ability.target with
      | .none => validProgram s false false ability.effects &&
          (ability.isManaAbility || !ability.effects.any (fun instruction =>
            match instruction.effect with | .addMana .. => true | _ => false))
      | .permanent kinds => !kinds.isEmpty && validProgram s true false ability.effects) &&
    (match ability.cost.counters with
      | none => true
      | some (_, amount) => amount > 0)) &&
  (profile.triggered.all fun ability =>
    validProgram s false (decide (ability.event = .damageToSource)) ability.effects)

private def validObject (s : State) (obj : GameObject) : Bool :=
  decide (obj.card.id.value < s.nextCardId ∧ obj.zone ≠ .stack) &&
  !(obj.card.characteristics.supertypes.contains "Legendary") &&
  (s.profile obj.card.definitionId).any (fun profile =>
    decide (obj.card.characteristics.cardTypes.Perm (profile.kinds.map PermanentKind.label)) &&
    decide (obj.card.characteristics.toughness = profile.baseToughness)) &&
  (obj.counters.all fun counter =>
    decide (obj.zone = .battlefield ∧
      (counter.kind = CounterKind.plusOne.label ∨ counter.kind = CounterKind.minusOne.label)))

private def validDeath (s : State) (frame : Frame) (definition : String) (death : DeathOrigin) : Bool :=
  decide (frame.context.source.value < death.graveyardObject.value ∧
    death.graveyardObject.value < s.game.nextObjectId ∧ death.card.value < s.nextCardId ∧
    (death.counters.map Counter.kind).Nodup) &&
  (death.counters.all fun counter => decide (counter.WellFormed ∧
    (counter.kind = CounterKind.plusOne.label ∨ counter.kind = CounterKind.minusOne.label))) &&
  (match s.game.findObject death.graveyardObject with
    | none => true
    | some object => decide (object.zone = .graveyard object.card.owner ∧
        object.card.id = death.card ∧ object.card.definitionId = definition))

private def validFrame (s : State) (frame : Frame) : Bool :=
  let definition := match frame.origin with | .activated d _ | .triggered d _ => d
  decide (frame.context.source.value < s.game.nextObjectId) &&
  (match s.game.findObject frame.context.source with
    | none => true
    | some source => decide (source.zone = .battlefield ∧ source.card.definitionId = definition ∧
      source.controller = some frame.context.controller)) &&
  (frame.instructions s).isSome &&
  (match frame.origin with
    | .activated .. => decide (frame.context.eventAmount = 0) && frame.context.death.isNone
    | .triggered d j => (s.profile d >>= fun p => p.triggered[j]?).any fun ability =>
        decide ((ability.event = .damageToSource) ↔ 0 < frame.context.eventAmount) &&
        (match ability.event, frame.context.death with
          | .sourceDies, some death => (s.game.findObject frame.context.source).isNone &&
              validDeath s frame d death
          | .sourceDies, none | _, some _ => false
          | _, none => true)) &&
  (match Frame.targetRule s frame with
    | some .none => frame.context.target.isNone
    | some (.permanent _) =>
      frame.context.target.any fun id => decide (id.value < s.game.nextObjectId)
    | none => false)

private def validEvent (s : State) (event : Event) : Bool :=
  let past (id : ObjectId) := decide (id.value < s.game.nextObjectId)
  match event with
  | .mana _ _ _ source => source.all past
  | .damage source (.permanent id) _ => past source && past id
  | .damage source (.player _) _ => past source
  | .move id .. | .counters id .. | .tapped id _ => past id
  | .token _ definition => (s.profile definition).any Profile.token
  | .life .. | .none => true

private def validTasks (s : State) (next : Continuation) : Bool :=
  next.tasks.all fun task =>
    match task with
    | .execute frame i tap =>
      validFrame s frame && ((frame.instructions s).any fun program => i ≤ program.length) &&
      (!tap || match frame.origin with
        | .activated d j => ((s.profile d >>= fun p => p.activated[j]?).any fun ability =>
            ability.isManaAbility && ability.cost.tap)
        | .triggered .. => false)
    | .propose event used =>
      validEvent s event && decide used.Nodup &&
      used.all (fun ref => (s.permanent ref.source).any fun (_, profile) =>
        decide (ref.index < profile.replacements.length))

private def validChoice (s : State) (input : Input) (next : Continuation) : Bool :=
  match input, next.tasks with
  | .replacement actor options, .propose event used :: _ =>
    decide (event.affected s = some actor ∧ options.length > 1 ∧
      options = (applicableReplacements s event used).map Prod.fst)
  | .orderTriggers actor count, [] =>
    let (holder, group) := nextTriggerGroup s
    decide (actor = holder ∧ 1 < count ∧ group.length = count) &&
    (collectSba s).isEmpty && (lossOutcome s.game.life none).isNone
  | .optional actor frame i, .execute rest j false :: _ =>
    validFrame s frame && decide (actor = frame.context.controller ∧ frame = rest ∧ i + 1 = j) &&
    ((frame.instructions s >>= fun program => program[i]?).any fun instruction =>
      instruction.optional && s.condition frame.context instruction.condition)
  | _, _ => false

def State.valid (s : State) : Bool :=
  decide s.game.WellFormed && s.step.hasPriority &&
  decide (s.catalog.map Profile.definitionId).Nodup && s.catalog.all (validProfile s) &&
  s.game.objects.all (validObject s) &&
  decide (s.tapped.Nodup ∧ s.summoningSick.Nodup ∧ (s.damage.map DamageMark.object).Nodup) &&
  s.tapped.all (fun id => (s.permanent id).isSome) && s.summoningSick.all s.creature &&
  (s.damage.all fun mark => mark.amount > 0 && s.creature mark.object) &&
  s.stack.all (validFrame s) &&
  (s.waiting.all fun frame => validFrame s frame &&
    match frame.origin with | .triggered .. => true | .activated .. => false) &&
  (match s.cursor with
    | .priority .. => s.waiting.isEmpty && (collectSba s).isEmpty &&
        (lossOutcome s.game.life none).isNone
    | .automatic next => validTasks s next
    | .choose input next => validTasks s next && validChoice s input next
    | .stepEnded => s.stack.isEmpty && s.waiting.isEmpty && (collectSba s).isEmpty &&
        decide (s.mana = .empty) && (lossOutcome s.game.life none).isNone
    | .gameOver outcome => s.waiting.isEmpty && decide (lossOutcome s.game.life none = some outcome))

inductive Status where
  | inputRequired
  | choiceRequired
  | suspended
  | stepEnded
  | gameOver
deriving DecidableEq, Repr

def Cursor.status : Cursor → Status
  | .priority .. => .inputRequired
  | .automatic _ => .suspended
  | .choose .. => .choiceRequired
  | .stepEnded => .stepEnded
  | .gameOver _ => .gameOver

structure Result where
  state : State
  events : List Trace
deriving DecidableEq, Repr

def automaticTick (s : State) : Except Error (State × List Trace) := do
  let .automatic next := s.cursor | throw .wrongCursor
  match next.tasks with
  | [] => settle s next
  | task :: rest => executeTask s { next with tasks := rest } task

def applyAction (s : State) : Action → Except Error (State × List Trace)
  | .pass actor => pass s actor
  | .activate actor source index target payment => activate s actor source index target payment
  | action => choose s action

private def checked (step : Except Error (State × List Trace)) : Except Error (State × List Trace) := do
  let result ← step
  if result.1.valid then return result else throw .invalidTransition

def Result.prepend (events : List Trace) : Except Error Result → Except Error Result
  | .ok result => .ok { result with events := events ++ result.events }
  | .error reason => .error reason

def continueFrom (s : State) : Nat → Except Error Result
  | 0 => .ok ⟨s, []⟩
  | fuel + 1 =>
    match s.cursor with
    | .automatic _ =>
      match checked (automaticTick s) with
      | .ok (next, events) => Result.prepend events (continueFrom next fuel)
      | .error reason => .error reason
    | _ => .ok ⟨s, []⟩

def advance (s : State) (fuel : Nat) : Except Error Result :=
  if s.valid then continueFrom s fuel else .error .invalidState

private def actCore (s : State) (action : Action) (fuel : Nat) : Except Error Result := do
  unless s.valid do throw .invalidState
  let (next, events) ← checked (applyAction s action)
  let result ← continueFrom next fuel
  return { result with events := events ++ result.events }

private def performPrepared (prep : Preparation) (action : Action) (fuel : Nat) :
    Except Error Result :=
  (actCore prep.core action fuel).map fun result => { result with state := prep.restore result.state }

def act (s : State) (action : Action) (fuel : Nat) : Except Error Result :=
  match s.cursor with
  | .priority .. => performPrepared (s.prepare action) action fuel
  | _ => actCore s action fuel

theorem act_addManaReserve (s : State) (action : Action) (fuel : Nat) (result : Result)
    (holder : PlayerId) (passed : Bool) (atPriority : s.cursor = .priority holder passed)
    (affordable : action.paymentDemand.Within s.mana)
    (step : act s action fuel = .ok result) (notEnded : result.state.cursor ≠ .stepEnded)
    (extra : Play.PlayerMana) :
    act (s.addManaReserve extra) action fuel =
      .ok { result with state := result.state.addManaReserve extra } := by
  have shifted : (s.addManaReserve extra).cursor = .priority holder passed := atPriority
  simp only [act, atPriority, performPrepared] at step
  simp only [act, shifted, State.prepare_addMana _ _ _ affordable, performPrepared]
  cases base : actCore (s.prepare action).core action fuel with
  | error reason => simp [base, Except.map] at step
  | ok actual =>
    simp [base, Except.map] at step ⊢
    subst result
    have notCoreEnded : actual.state.cursor ≠ .stepEnded := by
      simpa only [Preparation.restore_cursor] using notEnded
    rw [Preparation.restore_addMana _ _ _ notCoreEnded]
    exact ⟨rfl, rfl⟩

theorem act_addMarkReserve (s : State) (action : Action) (fuel : Nat) (result : Result)
    (holder : PlayerId) (passed : Bool) (atPriority : s.cursor = .priority holder passed)
    (id : ObjectId) (amount extra : Nat) (marks : s.damage = [⟨id, amount⟩])
    (positive : 0 < amount) (protectedMark : s.indestructible id = true)
    (step : act s action fuel = .ok result) :
    act (s.addMarkReserve id extra) action fuel =
      .ok { result with state := result.state.addMarkReserve id extra } := by
  have shifted : (s.addMarkReserve id extra).cursor = .priority holder passed := atPriority
  simp only [act, atPriority, performPrepared] at step
  simp only [act, shifted]
  rw [State.prepare_addMark _ _ _ _ _ marks positive protectedMark]
  simp only [performPrepared]
  cases base : actCore (s.prepare action).core action fuel with
  | error reason => simp [base, Except.map] at step
  | ok actual =>
    simp [base, Except.map] at step ⊢
    subst result
    rw [Preparation.restore_addMark _ _ _ _ _ (State.prepare_mark _ _ _ _ marks positive protectedMark)]
    exact ⟨rfl, rfl⟩

theorem advance_zero (s : State) (valid : s.valid = true) :
    advance s 0 = .ok ⟨s, []⟩ := by
  simp [advance, valid, continueFrom]

private theorem continue_input (s : State) (fuel : Nat)
    (atInput : ∀ next, s.cursor ≠ .automatic next) :
    continueFrom s fuel = .ok ⟨s, []⟩ := by
  cases fuel with
  | zero => rfl
  | succ fuel =>
    cases cursor : s.cursor <;> simp_all [continueFrom]

def resumeResult (result : Except Error Result) (fuel : Nat) : Except Error Result :=
  match result with
  | .ok initial => Result.prepend initial.events (continueFrom initial.state fuel)
  | .error reason => .error reason

theorem continue_add (s : State) (first extra : Nat) :
    continueFrom s (first + extra) = resumeResult (continueFrom s first) extra := by
  induction first generalizing s with
  | zero =>
    simp only [Nat.zero_add, continueFrom, resumeResult]
    cases continueFrom s extra <;> rfl
  | succ first induction =>
    rw [Nat.succ_add]
    by_cases running : ∃ next, s.cursor = .automatic next
    · obtain ⟨next, cursor⟩ := running
      simp only [continueFrom, cursor]
      generalize checked (automaticTick s) = step
      cases step with
      | error reason => rfl
      | ok step =>
        rcases step with ⟨changed, events⟩
        change Result.prepend events (continueFrom changed (first + extra)) =
          resumeResult (Result.prepend events (continueFrom changed first)) extra
        rw [induction changed]
        cases continueFrom changed first <;> simp only [resumeResult, Result.prepend]
        case ok partialResult =>
          cases continueFrom partialResult.state extra <;>
            simp [List.append_assoc]
    · have stopped : ∀ next, s.cursor ≠ .automatic next := by
        simpa only [not_exists] using running
      rw [continue_input s _ stopped, continue_input s _ stopped]
      simp [resumeResult, continue_input s _ stopped, Result.prepend]

end Mtg.Combo
