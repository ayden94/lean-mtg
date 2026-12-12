import Mtg.Mechanics.Battle
import Mtg.Mechanics.Casting
import Mtg.Mechanics.Faces

namespace Mtg.Mechanics
open Mtg.Play (ManaPool ManaCost)

structure SeatPool where
  seat : Seat
  available : ManaPool
deriving DecidableEq, Repr

structure FacedPermanent where
  printed : FacedObject
  turnUpCost : Option ManaCost := none
deriving DecidableEq, Repr

inductive CombatSpellEffect where
  | changeStats (change : Modification)
  | transform
deriving DecidableEq, Repr

structure CombatSpell where
  object : ObjectId
  owner : Seat
  costs : CastingCosts
  effect : CombatSpellEffect
deriving DecidableEq, Repr

inductive ScenarioFrame where
  | trigger (value : TokenTrigger)
  | spell (owner : Seat) (card : ObjectId) (target : ObjectId) (effect : CombatSpellEffect)
deriving DecidableEq, Repr

def ScenarioFrame.controller : ScenarioFrame → Seat
  | .trigger value => value.controller
  | .spell owner .. => owner

inductive ScenarioCursor where
  | declaration
  | assignDamage (remaining : List Seat) (assigned : List CombatDamage)
  | orderTriggers (actor nextHolder : Seat)
  | priority (current : Priority)
  | done
  | gameOver (outcome : MatchOutcome)
deriving DecidableEq, Repr

structure Scenario where
  seating : Seating
  battle : Battle
  cursor : ScenarioCursor := .declaration
  stack : List ScenarioFrame := []
  hands : List CombatSpell := []
  mana : List SeatPool := []
  graveyard : List (Seat × ObjectId) := []
  nextEffectId : Nat := 1
  faces : List FacedPermanent := []
deriving DecidableEq, Repr

inductive ScenarioAction where
  | declareAttackers (actor : Seat) (attacks : List Attack)
  | declareBlockers (actor : Seat) (blocks : List Block)
  | assignDamage (actor : Seat) (batch : List CombatDamage)
  | orderTriggers (actor : Seat) (bottomToTop : List Nat)
  | pass (actor : Seat)
  | cast (actor : Seat) (card target : ObjectId) (selection : CostSelection) (payment : ManaPool)
  | turnFaceUp (actor : Seat) (object : ObjectId) (payment : ManaPool)
  | concede (actor : Seat)
deriving DecidableEq, Repr

inductive ScenarioError where
  | wrongCursor | wrongPlayer | invalidChoice | invalidState
  | combat (reason : CombatError)
  | battle (reason : BattleError)
  | invalidSpell
  | casting (reason : CastingError)
  | invalidFace (reason : FaceError)
deriving DecidableEq, Repr

def Scenario.start (players : List CombatPlayer) (active : Seat) (field : Battlefield)
    (nextObjectId : Nat) (hands : List CombatSpell := []) (mana : List SeatPool := [])
    (faces : List FacedPermanent := []) :
    Except ScenarioError Scenario := do
  let facesOnField ← faces.mapM fun face => do
    unless face.printed.zone = .battlefield do throw (.invalidFace .wrongZone)
    let some characteristics := face.printed.publicCharacteristics
      | throw (.invalidFace .wrongFace)
    return characteristics
  unless field.faceDown.isEmpty do throw .invalidState
  let faceDown := faces.filterMap fun object =>
    match object.printed.orientation with | .down _ => some object.printed.id | _ => none
  let field := { field with printed := field.printed ++ facesOnField, faceDown }
  let seating : Seating := { turnOrder := players.map CombatPlayer.seat }
  unless seating.valid && seating.isPresent active &&
    players.all (fun player => decide (player.life > 0)) do throw .invalidState
  unless (field.printed.map Evaluated.object ++ hands.map CombatSpell.object).Nodup ∧
    (field.status.map PermanentStatus.object).Nodup ∧
    (mana.map SeatPool.seat).Nodup ∧
    (field.effects.map ContinuousEffect.id).Nodup do throw .invalidState
  unless field.printed.all (fun object =>
      seating.isPresent object.controller && decide (object.object.value < nextObjectId)) &&
      field.status.all (fun status => field.printed.any (·.object == status.object)) &&
      hands.all (fun card => seating.isPresent card.owner && card.object.value < nextObjectId &&
        (match card.effect with
          | .changeStats (.setStats ..) | .changeStats (.adjustStats ..)
          | .transform => true | _ => false)) &&
      mana.all (fun pool => seating.isPresent pool.seat) do
    throw .invalidState
  unless field.effects.all (fun effect =>
      !effect.changes.isEmpty && effect.source.all (fun source =>
        field.printed.any (·.object == source)) &&
      effect.changes.all (fun change => match change with
        | .setController seat => seating.isPresent seat
        | _ => true)) do throw .invalidState
  let evaluated := field.evaluate.evaluated
  unless evaluated.all (fun object =>
      !object.characteristics.cardTypes.contains "Creature" ||
        (object.characteristics.power.isSome &&
          object.characteristics.toughness.any (fun toughness =>
            toughness > 0 && (object.keywords.contains .indestructible ||
              decide (toughness > Int.ofNat (field.statusOf object.object).damage))))) &&
      field.status.all (fun status => !status.dealtDeathtouch) do throw .invalidState
  let combat : Combat := { active, opponents := seating.after active }
  let nextEffectId := field.effects.foldl (fun next effect => max next (effect.id + 1)) 1
  return {
    seating, battle := { seats := players, field, combat, nextObjectId },
    hands, mana, nextEffectId, faces }

private def Scenario.turnOrder (scenario : Scenario) : List Seat :=
  scenario.seating.apnap scenario.battle.combat.active

private def Scenario.dropSeats (scenario : Scenario) (lost : List Seat) : Scenario :=
  let seating := lost.foldl (fun seats seat => (seats.leave seat).getD seats) scenario.seating
  { scenario with
    seating
    stack := scenario.stack.filter fun frame => decide (frame.controller ∉ lost)
    hands := scenario.hands.filter fun card => decide (card.owner ∉ lost)
    mana := scenario.mana.filter fun pool => decide (pool.seat ∉ lost)
    graveyard := scenario.graveyard.filter fun entry => decide (entry.1 ∉ lost) }

private def Scenario.doneIfTerminal (scenario : Scenario) : Scenario :=
  match scenario.seating.outcome with
  | none => scenario
  | some outcome => { scenario with cursor := .gameOver outcome }

private def Scenario.updateBattle (scenario : Scenario) (battle : Battle) : Scenario :=
  { scenario with
    battle
    faces := scenario.faces.filter fun face => battle.field.printed.any (·.object == face.printed.id) }

private def Scenario.settle (scenario : Scenario) : Nat → Scenario × List BattleTrace
  | 0 => (scenario, [])
  | fuel + 1 =>
    let lost := scenario.battle.seats.filterMap fun player =>
      if player.life ≤ 0 then some player.seat else none
    let (battle, events) := scenario.battle.settleBatch lost
    let next := ((scenario.updateBattle battle).dropSeats lost).doneIfTerminal
    match next.cursor with
    | .gameOver _ => ({ next with battle := { next.battle with waiting := [] } },
      events.filter fun event => match event with | .queued _ => false | _ => true)
    | _ =>
      if events.isEmpty then (next, []) else
        let (settled, later) := next.settle fuel
        (settled, events ++ later)

private def Scenario.withBattle (scenario : Scenario) (battle : Battle) :
    Scenario × List BattleTrace :=
  (scenario.updateBattle battle).settle (battle.field.printed.length + battle.seats.length + 1)

private def Scenario.enqueue (scenario : Scenario) (actor : Seat) (topFirst : List TokenTrigger) :
    Scenario :=
  { scenario with
    battle := { scenario.battle with
      waiting := scenario.battle.waiting.filter fun trigger => trigger.controller != actor }
    stack := topFirst.map ScenarioFrame.trigger ++ scenario.stack }

private def Scenario.placeTriggers (scenario : Scenario) (holder : Seat) : List Seat → Scenario
  | [] => { scenario with cursor := .priority { holder } }
  | actor :: rest =>
    let waiting := scenario.battle.waiting.filter fun trigger => trigger.controller == actor
    match waiting with
    | [] => scenario.placeTriggers holder rest
    | [trigger] => (scenario.enqueue actor [trigger]).placeTriggers holder rest
    | _ => { scenario with cursor := .orderTriggers actor holder }

private def Scenario.beginPriority (scenario : Scenario) (requested : Option Seat := none) : Scenario :=
  match scenario.cursor with
  | .gameOver _ => scenario
  | _ =>
    let order := scenario.turnOrder
    let holder := match requested with
      | none => order.head?
      | some seat =>
        if scenario.seating.isPresent seat then some seat
        else (scenario.seating.after seat).head?
    match holder with
    | some holder => scenario.placeTriggers holder order
    | none => scenario.doneIfTerminal

private def Scenario.endPriority (scenario : Scenario) :
    Except ScenarioError (Scenario × List BattleTrace) := do
  if scenario.battle.combat.cursor = .endCombat then
    let combat := { scenario.battle.combat with engagements := [], blocking := [] }
    return ({ scenario with battle := { scenario.battle with combat }, mana := [], cursor := .done }, [])
  let (battle, traces) ←
    (scenario.battle.advanceCombat .endPriority).mapError ScenarioError.combat
  let (next, departures) := scenario.withBattle battle
  let next := { next with mana := [] }
  let next := match battle.combat.cursor with
    | .afterBlockers | .endCombat => next.beginPriority
    | .damage _ => { next with cursor := .assignDamage next.turnOrder [] }
    | _ => { next with cursor := .declaration }
  return (next, traces ++ departures)

private def Scenario.legalSpellTarget (scenario : Scenario) (effect : CombatSpellEffect)
    (target : ObjectId) : Bool :=
  match effect with
  | .changeStats _ => scenario.battle.field.combatants.any (·.object == target)
  | .transform => scenario.faces.any (·.printed.id == target)

private def Scenario.applyFacing (scenario : Scenario) (face : FacedObject) :
    Except ScenarioError (Scenario × List BattleTrace) := do
  let some evaluated := face.publicCharacteristics | throw (.invalidFace .wrongFace)
  let concealed := match face.orientation with | .down _ => true | _ => false
  let (battle, events) := scenario.battle.changeFacing evaluated concealed
  let faces := scenario.faces.map fun entry =>
    if entry.printed.id == face.id then
      { entry with printed := { face with controller := entry.printed.controller } }
    else entry
  let (next, departures) := ({ scenario with faces } : Scenario).withBattle battle
  return (next, events ++ departures)

private def Scenario.resolveTop (scenario : Scenario) :
    Except ScenarioError (Scenario × List BattleTrace) := do
  let frame :: rest := scenario.stack | throw .invalidState
  let popped := { scenario with stack := rest }
  match frame with
  | .trigger trigger =>
    let battle := { scenario.battle with waiting := [trigger] }
    let (battle, traces) ← battle.resolveSingleTrigger.mapError ScenarioError.battle
    let (next, departures) := popped.withBattle battle
    return (next.beginPriority, traces ++ departures)
  | .spell owner card target spellEffect =>
    let newId : ObjectId := ⟨popped.battle.nextObjectId⟩
    let finished := { popped with
      battle := { popped.battle with nextObjectId := popped.battle.nextObjectId + 1 }
      graveyard := (owner, newId) :: popped.graveyard }
    if !scenario.legalSpellTarget spellEffect target then
      return (finished.beginPriority, [.spellResolved card newId false])
    match spellEffect with
    | .transform =>
      let some face := scenario.faces.find? (·.printed.id == target) | throw .invalidState
      match face.printed.transform with
      | .error _ => return (finished.beginPriority, [.spellResolved card newId false])
      | .ok changed =>
        let (next, traces) ← finished.applyFacing changed
        return (next.beginPriority, [.spellResolved card newId true, .transformed target] ++ traces)
    | .changeStats change =>
      let field := scenario.battle.field
      let effect : ContinuousEffect := {
        id := scenario.nextEffectId
        timestamp := field.effects.foldl (fun next effect => max next (effect.timestamp + 1)) 1
        selector := .object target
        changes := [change] }
      let (battle, traces) ← (finished.battle.installEffect effect).mapError ScenarioError.battle
      let (next, departures) :=
        ({ finished with nextEffectId := scenario.nextEffectId + 1 } : Scenario).withBattle battle
      return (next.beginPriority, [.spellResolved card newId true] ++ traces ++ departures)

private def Scenario.cast (scenario : Scenario) (current : Priority) (actor : Seat)
    (card target : ObjectId) (selection : CostSelection) (payment : ManaPool) :
    Except ScenarioError (Scenario × List BattleTrace) := do
  let some nextPriority := current.takeAction scenario.seating actor | throw .wrongPlayer
  let some spell := scenario.hands.find? (fun item => item.object == card && item.owner == actor)
    | throw .invalidSpell
  unless scenario.legalSpellTarget spell.effect target do throw .invalidSpell
  let available := ((scenario.mana.find? (·.seat == actor)).map SeatPool.available).getD {}
  let total ← (lockCastingCost spell.costs selection).mapError ScenarioError.casting
  let remaining ← (total.pay available payment).mapError ScenarioError.casting
  let battle := scenario.battle
  let stackId : ObjectId := ⟨battle.nextObjectId⟩
  return ({ scenario with
    battle := { battle with nextObjectId := battle.nextObjectId + 1 }
    cursor := .priority nextPriority
    hands := scenario.hands.filter (·.object != card)
    mana := ⟨actor, remaining⟩ :: scenario.mana.filter (·.seat != actor)
    stack := .spell actor stackId target spell.effect :: scenario.stack }, [.spellCast card stackId])

private def Scenario.turnUp (scenario : Scenario) (current : Priority) (actor : Seat)
    (object : ObjectId) (payment : ManaPool) : Except ScenarioError (Scenario × List BattleTrace) := do
  unless (current.takeAction scenario.seating actor).isSome do throw .wrongPlayer
  let some entry := scenario.faces.find? (·.printed.id == object) | throw (.invalidFace .wrongFace)
  let some cost := entry.turnUpCost | throw (.invalidFace .unsupportedFace)
  let some evaluated := scenario.battle.field.evaluate.evaluated.find? (·.object == object)
    | throw (.invalidFace .wrongFace)
  let original := { entry.printed with controller := evaluated.controller }
  let face ← (original.turnUp actor).mapError ScenarioError.invalidFace
  let available := ((scenario.mana.find? (·.seat == actor)).map SeatPool.available).getD {}
  let remaining ← (LockedCost.mk {} cost |>.pay available payment).mapError ScenarioError.casting
  let paid := { scenario with mana := ⟨actor, remaining⟩ :: scenario.mana.filter (·.seat != actor) }
  let (next, traces) ← paid.applyFacing face
  return (next.beginPriority (some actor), .turnedUp object :: traces)

private def Scenario.applyPriority (scenario : Scenario) (result : PriorityResult) :
    Except ScenarioError (Scenario × List BattleTrace) :=
  match result with
  | .handOff current => .ok ({ scenario with cursor := .priority current }, [])
  | .resolveTop => scenario.resolveTop
  | .endStep => scenario.endPriority

private def Scenario.declare (scenario : Scenario) (action : CombatAction) :
    Except ScenarioError (Scenario × List BattleTrace) := do
  let (battle, traces) ← (scenario.battle.advanceCombat action).mapError ScenarioError.combat
  let (next, departures) := scenario.withBattle battle
  let next := match next.battle.combat.cursor with
    | .afterAttackers | .afterBlockers | .afterDamage _ => next.beginPriority
    | _ => next
  return (next, traces ++ departures)

def Scenario.act (scenario : Scenario) (action : ScenarioAction) :
    Except ScenarioError (Scenario × List BattleTrace) := do
  match scenario.cursor, action with
  | .done, _ | .gameOver _, _ => throw .wrongCursor
  | cursor, .concede actor =>
    unless scenario.seating.isPresent actor do throw .wrongPlayer
    let battle := scenario.battle.departure actor
    let removed := (scenario.dropSeats [actor]).updateBattle battle
    let (next, departures) :=
      match removed.doneIfTerminal.cursor with
      | .gameOver outcome => ({ removed with cursor := .gameOver outcome }, [])
      | _ => removed.withBattle battle
    let (next, traces) ← match next.cursor with
      | .gameOver _ => pure (next, [])
      | _ =>
        match cursor with
        | .priority current =>
          let some priority := current.onDeparture next.seating | throw .invalidState
          pure (if next.battle.waiting.isEmpty then { next with cursor := .priority priority }
            else next.beginPriority (some priority.holder), [])
        | .orderTriggers orderingActor holder =>
          pure (if actor = orderingActor then next.beginPriority (some holder) else next, [])
        | .assignDamage .. =>
          -- A departure can remove sources or recipients of earlier assignments.
          -- Start a fresh assignment round on the updated board.
          pure ({ next with cursor := .assignDamage next.turnOrder [] }, [])
        | .declaration =>
          pure (match next.battle.combat.cursor with
            | .afterBlockers => next.beginPriority
            | .attackers =>
              if actor = next.battle.combat.active then
                ({ next with battle := { next.battle with
                  combat := { next.battle.combat with cursor := .endCombat } } } : Scenario).beginPriority
              else next
            | _ => next, [])
        | _ => pure (next, [])
    return (next, [.lost [actor]] ++ departures ++ traces)
  | .priority current, .pass actor =>
    let some result := current.pass scenario.seating actor scenario.stack.isEmpty
      | throw .wrongPlayer
    scenario.applyPriority result
  | .priority current, .cast actor card target selection payment =>
    scenario.cast current actor card target selection payment
  | .priority current, .turnFaceUp actor object payment =>
    scenario.turnUp current actor object payment
  | .declaration, .declareAttackers actor attacks => scenario.declare (.attack actor attacks)
  | .declaration, .declareBlockers actor blocks => scenario.declare (.block actor blocks)
  | .assignDamage (holder :: rest) assigned, .assignDamage actor batch =>
    unless actor = holder do throw .wrongPlayer
    let combat := scenario.battle.combat
    let .damage step := combat.cursor | throw .invalidState
    let checked := checkCombatDamage scenario.battle.field.combatants combat.engagements step batch
      (some actor)
    let () ← checked.mapError ScenarioError.combat
    if rest.isEmpty then scenario.declare (.assign (assigned ++ batch))
    else return ({ scenario with cursor := .assignDamage rest (assigned ++ batch) }, [])
  | .orderTriggers orderingActor holder, .orderTriggers actor order =>
    unless actor = orderingActor do throw .wrongPlayer
    let choices := scenario.battle.waiting.filter fun trigger => trigger.controller == actor
    unless order.Perm (List.range choices.length) do throw .invalidChoice
    let frames ← order.reverse.mapM fun index => do
      let some frame := choices[index]? | throw .invalidChoice
      return frame
    return ((scenario.enqueue actor frames).beginPriority (some holder), [])
  | _, _ => throw .wrongCursor

end Mtg.Mechanics
