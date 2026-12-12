import Mtg.Protocol.MechanicsRequest

namespace Mtg.Tests.M5
open Mtg.Mechanics
open Lean

private def expect (name : String) (holds : Bool) : IO Unit :=
  unless holds do throw (IO.userError name)

private def unwrap {α : Type} (result : Except CombatError α) : IO α :=
  match result with
  | .ok value => pure value
  | .error reason => throw (IO.userError (reprStr reason))

private def accepts (result : Except CombatError Unit) : Bool :=
  match result with | .ok () => true | .error _ => false

private def run (scenario : Scenario) (actions : List ScenarioAction) : IO Scenario :=
  actions.foldlM (fun current action =>
    match current.act action with
    | .ok (changed, _) => pure changed
    | .error reason => throw (IO.userError (reprStr reason))) scenario

private def replayWire (players : List CombatPlayer) (active : Seat) (field : Battlefield)
    (nextObjectId : Nat) (actions : List ScenarioAction) (hands : List CombatSpell := [])
    (mana : List SeatPool := []) (faces : List FacedPermanent := []) : IO (UInt32 × Json) := do
  let request := Json.mkObj [("version", toJson (6 : Nat)), ("operation", toJson "replayCombat"),
    ("players", toJson players), ("active", toJson active), ("field", toJson field),
    ("nextObjectId", toJson nextObjectId), ("actions", toJson actions),
    ("hands", toJson hands), ("mana", toJson mana), ("faces", toJson faces)]
  let output ← IO.Process.output { cmd := ".lake/build/bin/mtg" } (some request.compress)
  match Json.parse output.stdout with
  | .ok response => return (output.exitCode, response)
  | .error error => throw (IO.userError s!"Invalid v6 response: {error}")

def runCombatTests : IO Unit := do
  let active : Seat := ⟨1⟩
  let defender : Seat := ⟨2⟩
  let spectator : Seat := ⟨3⟩
  let attacker : Combatant := {
    object := ⟨1⟩, controller := active, power := 5, toughness := 3,
    summoningSick := true, keywords := [.haste, .vigilance, .flying, .menace, .trample, .doubleStrike] }
  let guard : Combatant := {
    object := ⟨2⟩, controller := defender, power := 2, toughness := 2, keywords := [.reach] }
  let wing : Combatant := {
    object := ⟨3⟩, controller := defender, power := 2, toughness := 3, keywords := [.flying] }
  let board := [attacker, guard, wing]
  let (attacks, taps) ← unwrap (declareAttackers board active [defender, spectator]
    [⟨attacker.object, defender⟩])
  expect "Attack declaration: haste and vigilance -> sick creature attacks without tapping" taps.isEmpty
  expect "Block declaration: lone reach blocker against menace -> rejected"
    (match declareBlockers board defender attacks [⟨guard.object, attacker.object⟩] with
     | .error .invalidBlockers => true | _ => false)
  let blocked ← unwrap (declareBlockers board defender attacks
    [⟨guard.object, attacker.object⟩, ⟨wing.object, attacker.object⟩])
  let noOverflow : List CombatDamage :=
    [⟨attacker.object, .creature guard.object, 2⟩, ⟨attacker.object, .creature wing.object, 3⟩]
  let premature : List CombatDamage :=
    [⟨attacker.object, .creature guard.object, 2⟩, ⟨attacker.object, .creature wing.object, 2⟩,
     ⟨attacker.object, .player defender, 1⟩]
  let first := firstStrikeParticipants board [attacker.object, guard.object, wing.object]
  expect "First strike: double striker vs two regular blockers -> only the attacker assigns"
    (decide (first = [attacker.object]) && accepts (checkCombatDamage board blocked .first noOverflow))
  expect "Trample: overflow before every blocker is assigned lethal -> rejected"
    (match checkCombatDamage board blocked .first premature with
     | .error .invalidDamage => true | _ => false)

  let after := removeFromCombat (removeFromCombat blocked guard.object) wing.object
  let withoutTrample := { attacker with keywords := [.doubleStrike] }
  expect "Second strike: all blockers left -> blocked non-trampler assigns nothing"
    (accepts (checkCombatDamage [withoutTrample] after (.second first) []))
  expect "Second strike: all blockers left -> double striker with trample assigns all to defender"
    (accepts (checkCombatDamage [attacker] after (.second first)
      [⟨attacker.object, .player defender, 5⟩]))

  let combat : Combat := { active, opponents := [spectator, defender] }
  let (declared, _) ← unwrap (combat.advance board (.attack active [⟨attacker.object, defender⟩]))
  let (blocking, _) ← unwrap (declared.advance board .endPriority)
  let (blocked, _) ← unwrap (blocking.advance board (.block defender
    [⟨guard.object, attacker.object⟩, ⟨wing.object, attacker.object⟩]))
  let (firstDamage, _) ← unwrap (blocked.advance board .endPriority)
  let (afterDamage, damageEvents) ← unwrap (firstDamage.advance board (.assign noOverflow))
  expect "Combat order: first-strike assignments -> one simultaneous damage event before priority"
    (decide (damageEvents = [.dealDamage noOverflow] ∧
      afterDamage.cursor = .afterDamage (some (.second [attacker.object]))))
  let (secondDamage, _) ← unwrap (((afterDamage.remove guard.object).remove wing.object).advance
    [attacker] .endPriority)
  let overflow : List CombatDamage := [⟨attacker.object, .player defender, 5⟩]
  let (afterSecond, secondEvents) ← unwrap (secondDamage.advance [attacker] (.assign overflow))
  expect "Combat order: after the second strike -> no third damage step"
    (decide (secondEvents = [.dealDamage overflow] ∧ afterSecond.cursor = .afterDamage none))

  let printed := [attacker, guard].map fun creature =>
    { object := creature.object, controller := creature.controller,
      characteristics := {
        name := "Fixture", cardTypes := ["Creature"], power := some 2, toughness := some 2 } :
      Evaluated }
  let battle : Battle := {
    seats := [⟨active, 20⟩, ⟨defender, 20⟩],
    field := { printed, effects := [
      { id := 1, timestamp := 1, selector := .object attacker.object,
        changes := [.adjustStats 1 0] }] },
    combat := {
      active, opponents := [defender],
      engagements := [⟨⟨attacker.object, defender⟩, [guard.object], true, true⟩],
      blocking := [guard.object],
      cursor := .damage .single } }
  let assigned : List CombatDamage :=
    [⟨attacker.object, .creature guard.object, 3⟩, ⟨guard.object, .creature attacker.object, 2⟩]
  let (damaged, damageTraces) ← unwrap (battle.advanceCombat (.assign assigned))
  let (settled, sbaTraces) := damaged.settle
  expect "Battle: layered power and simultaneous lethal -> both creatures die in one SBA batch"
    (settled.field.printed.isEmpty &&
      decide (damageTraces ++ sbaTraces =
        [.combat (.dealDamage assigned), .died [attacker.object, guard.object]]))

  let [first, second] := printed | throw (IO.userError "Expected two printed combatants")
  let watcher := { first with text := [.whenSubtypeDies "Cleric" true
    { subtype := "Zombie", colors := [.black], power := 2, toughness := 2 }] }
  let dying := { second with
    controller := active, characteristics := { second.characteristics with
      subtypes := ["Aetherborn"] } }
  let machine : Battle := {
    battle with
    nextObjectId := 3,
    field := { printed := [watcher, dying], effects := [
      { id := 1, timestamp := 1, selector := .object watcher.object,
        changes := [.replaceSubtype "Cleric" "Aetherborn", .replaceSubtype "Zombie" "Sliver"] }] } }
  let .ok (afterDeath, _) := machine.installEffect {
    id := 2, timestamp := 2, selector := .object dying.object, changes := [.adjustStats (-2) (-2)] }
    | throw (IO.userError "Selected tape creature did not reach its state-based check")
  let .ok (written, _) := afterDeath.resolveSingleTrigger
    | throw (IO.userError "Expected one executable trigger for the rewritten creature type")
  expect "Typed text: rewritten death trigger -> creates the rewritten replacement symbol"
    (decide (written.field.printed[1]?.map (·.characteristics.subtypes) = some ["Sliver"] ∧
      written.field.printed[1]?.map (·.object) = some ⟨3⟩))

  let players : List CombatPlayer := [⟨active, 20⟩, ⟨defender, 20⟩, ⟨spectator, 20⟩]
  let field : Battlefield := { printed := [first] }
  let .ok table := Scenario.start players active field 2
    | throw (IO.userError "valid three-player battlefield rejected")
  let script : List ScenarioAction := [
    .declareAttackers active [⟨attacker.object, defender⟩], .pass active, .concede defender,
    .pass spectator, .pass active, .pass active, .pass spectator,
    .assignDamage active [], .assignDamage spectator [],
    .pass active, .pass spectator, .pass active, .pass spectator]
  let final ← run table script
  expect "Three-player combat: defending player concedes at priority -> no damage to a departed defender"
    (decide (final.cursor = .done ∧ final.battle.seats = [⟨active, 20⟩, ⟨spectator, 20⟩]))
  let (exit, response) ← replayWire players active field 2 script
  expect "CLI v6: replayed three-player combat -> complete checked state"
    (exit == 0 && (match response.getObjVal? "state" with
      | .ok state => state == toJson final | _ => false))
  let (invalidExit, invalid) ← replayWire players active field 2 [.pass active]
  expect "CLI v6: priority pass before an attack declaration -> rejected"
    (invalidExit == 1 && (match invalid.getObjValAs? String "code" with
      | .ok code => code == "illegal_action" | _ => false))

  let fragile := { first with characteristics := {
    first.characteristics with power := some 0, toughness := some 0 } }
  let anthem : Evaluated := {
    object := ⟨2⟩, controller := spectator, characteristics := { name := "Anthem", cardTypes := ["Artifact"] } }
  let anthemField : Battlefield := {
    printed := [fragile, anthem],
    effects := [{
      id := 1, timestamp := 1, source := some anthem.object,
      selector := .object fragile.object, changes := [.adjustStats 1 1] }] }
  let departureScript : List ScenarioAction :=
    [.declareAttackers active [⟨fragile.object, defender⟩], .pass active, .concede spectator]
  let (departureExit, departure) ← replayWire players active anthemField 3 departureScript
  let departureState : Except String Json := do
    let state ← departure.getObjVal? "state"
    let battle ← state.getObjVal? "battle"
    let field ← battle.getObjVal? "field"
    field.getObjVal? "printed"
  expect "CLI v6: source leaves on concession -> zero-toughness SBA before priority"
    (departureExit == 0 && (match departureState, departure.getObjValAs? (List Json) "events" with
      | .ok field, .ok events =>
        field == toJson ([] : List Evaluated) && events.any (fun entry =>
          (entry.getObjVal? "event").toOption == some (toJson (BattleTrace.died [fragile.object])))
      | _, _ => false))
  let rescue : CombatSpell := {
    object := ⟨3⟩, owner := defender, costs := { normal := some ⟨0, {}⟩ },
    effect := .changeStats (.adjustStats 0 1) }
  let (rescueExit, denied) ← replayWire players active anthemField 4
    (departureScript ++ [.cast defender rescue.object fragile.object {} {}]) [rescue]
  expect "CLI v6: post-departure priority cannot save a creature already lost to SBA"
    (rescueExit == 1 && (match denied.getObjValAs? String "message" with
      | .ok message => message == reprStr ScenarioError.invalidSpell | _ => false))

  let controlEffect : ContinuousEffect := {
    id := 1, timestamp := 1, source := some anthem.object,
    selector := .object first.object, changes := [.setController spectator] }
  let controlField : Battlefield := { printed := [first, anthem], effects := [controlEffect] }
  let declareAfterDeparture : List ScenarioAction :=
    [.concede spectator, .declareAttackers active [⟨first.object, defender⟩]]
  let (regainedExit, regained) ← replayWire players active controlField 3 declareAfterDeparture
  expect "CLI v6: regaining control before combat does not allow attacking without haste"
    (regainedExit == 1 &&
      (regained.getObjValAs? String "message").toOption ==
        some (reprStr (ScenarioError.combat .invalidAttackers)))
  let (hasteExit, _) ← replayWire players active
    { controlField with printed := [{ first with keywords := [.haste] }, anthem] }
    3 declareAfterDeparture
  expect "CLI v6: haste permits an attack immediately after a control change" (hasteExit == 0)
  let (uninterruptedExit, _) ← replayWire players active
    { controlField with effects := [] } 3 declareAfterDeparture
  expect "CLI v6: an unrelated departure does not invalidate continuous control" (uninterruptedExit == 0)

  let duelPlayers : List CombatPlayer := [⟨active, 20⟩, ⟨defender, 20⟩]
  let duelField : Battlefield := { printed }
  let untilDamage : List ScenarioAction := [
    .declareAttackers active [⟨attacker.object, defender⟩], .pass active, .pass defender,
    .declareBlockers defender [⟨guard.object, attacker.object⟩], .pass active, .pass defender]
  let (duelExit, duelResult) ← replayWire duelPlayers active duelField 3 (untilDamage ++ [
    .assignDamage active [⟨attacker.object, .creature guard.object, 2⟩],
    .assignDamage defender [⟨guard.object, .creature attacker.object, 2⟩]])
  let noCreatures : Except String (List Evaluated) := do
    let state ← duelResult.getObjVal? "state"
    let battle ← state.getObjVal? "battle"
    let field ← battle.getObjVal? "field"
    field.getObjValAs? _ "printed"
  expect "CLI v6: defending player assigns last -> both lethal hits commit together"
    (duelExit == 0 && (match noCreatures with | .ok [] => true | _ => false))

  -- Compare survival with XMage FirstStrikeTest in both combat roles.
  for strikesFirst in [first, second] do
    let victim := if strikesFirst.object == first.object then second else first
    let field : Battlefield := { printed := printed.map fun object =>
      if object.object == strikesFirst.object then { object with keywords := [.firstStrike] }
      else object }
    let hit : CombatDamage := ⟨strikesFirst.object, .creature victim.object, 2⟩
    let .ok initial := Scenario.start duelPlayers active field 3
      | throw (IO.userError "First-strike comparison fixture was rejected")
    let final ← run initial (untilDamage ++ [
      .assignDamage active (if strikesFirst.controller == active then [hit] else []),
      .assignDamage defender (if strikesFirst.controller == defender then [hit] else []),
      .pass active, .pass defender, .assignDamage active [], .assignDamage defender []])
    expect "XMage comparison: first striker survives, regular creature dies, and no player takes damage"
      (decide (final.battle.field.printed.map Evaluated.object = [strikesFirst.object] ∧
        final.battle.seats = duelPlayers))

  let survivors : Battlefield := { printed := printed.map fun object =>
    { object with characteristics := { object.characteristics with toughness := some 3 } } }
  let .ok survivingDuel := Scenario.start duelPlayers active survivors 3
    | throw (IO.userError "Surviving blockers fixture was rejected")
  let endWindow ← run survivingDuel (untilDamage ++ [
    .assignDamage active [⟨attacker.object, .creature guard.object, 2⟩],
    .assignDamage defender [⟨guard.object, .creature attacker.object, 2⟩],
    .pass active, .pass defender])
  expect "End-of-combat priority preserves live attacker and blocker"
    (decide (endWindow.battle.combat.cursor = .endCombat ∧
      endWindow.cursor = .priority ⟨active, []⟩ ∧
      endWindow.battle.combat.participants = [attacker.object, guard.object]))
  let ended ← run endWindow [.pass active, .pass defender]
  expect "Closing end-of-combat priority clears membership without changing the battlefield or life"
    (decide (ended.cursor = .done ∧ ended.battle.combat.participants = [] ∧
      ended.battle.field = endWindow.battle.field ∧ ended.battle.seats = duelPlayers))

  let inactive : Evaluated := {
    second with characteristics := { name := "Animated artifact", cardTypes := ["Artifact"] } }
  let animator := { second with object := ⟨3⟩ }
  let animationField : Battlefield := {
    printed := [first, inactive, animator],
    effects := [{
      id := 1, timestamp := 1, source := some animator.object,
      selector := .object inactive.object, changes := [.addType "Creature", .setStats 2 2] }] }
  let shrinkSpell : CombatSpell := {
    object := ⟨4⟩, owner := active, costs := { normal := some ⟨0, {}⟩ },
    effect := .changeStats (.adjustStats 0 (-2)) }
  let losesAnimation := untilDamage.take 4 ++ [
    .cast active shrinkSpell.object animator.object {} {},
    .pass active, .pass defender, .pass active, .pass defender]
  let (emptyExit, _) ← replayWire duelPlayers active animationField 5
    (losesAnimation ++ [.assignDamage active [], .assignDamage defender []]) [shrinkSpell]
  let (obsoleteExit, obsolete) ← replayWire duelPlayers active animationField 5
    (losesAnimation ++ [.assignDamage active [⟨attacker.object, .creature inactive.object, 2⟩]])
    [shrinkSpell]
  expect "CLI v6: blocker stops being a creature -> no legal recipient, but attacker stays blocked"
    (emptyExit == 0 && obsoleteExit == 1 && (match obsolete.getObjValAs? String "code" with
      | .ok code => code == "illegal_action" | _ => false))

  let lone := { inactive with controller := active }
  let soleAttackerField := { animationField with printed := [lone, animator] }
  let .ok sole := Scenario.start duelPlayers active soleAttackerField 5 [shrinkSpell]
    | throw (IO.userError "Sole attacking artifact fixture was rejected")
  let beforeEmptyBlockers ← run sole [
    .declareAttackers active [⟨lone.object, defender⟩],
    .cast active shrinkSpell.object animator.object {} {},
    .pass active, .pass defender, .pass active, .pass defender]
  expect "All declared attackers cease attacking: the defending player can submit empty blockers"
    (decide (beforeEmptyBlockers.battle.combat.cursor = .blockers [defender]))
  let afterEmptyBlockers ← run beforeEmptyBlockers [.declareBlockers defender []]
  expect "All declared attackers cease attacking: the empty blocker step still gives priority"
    (decide (afterEmptyBlockers.battle.combat.engagements = [] ∧
      afterEmptyBlockers.battle.combat.cursor = .afterBlockers ∧
      afterEmptyBlockers.cursor = .priority ⟨active, []⟩))
  let afterEmptyDamage ← run afterEmptyBlockers [
    .pass active, .pass defender, .assignDamage active [], .assignDamage defender []]
  expect "All declared attackers cease attacking: empty damage step still gives priority"
    (decide (afterEmptyDamage.battle.combat.cursor = .afterDamage none ∧
      afterEmptyDamage.cursor = .priority ⟨active, []⟩))
  let afterNoDeclaration ← run sole [.declareAttackers active [], .pass active, .pass defender]
  expect "No declared attackers: skip both the blockers and combat damage steps"
    (decide (afterNoDeclaration.battle.combat.cursor = .endCombat))

  let ordinary := { first with object := ⟨3⟩ }
  let strikeBlocker := { second with keywords := [.firstStrike] }
  for keywords in [[CombatKeyword.firstStrike], []] do
    let field : Battlefield := { printed := [first, { strikeBlocker with keywords }, ordinary] }
    let .ok strike := Scenario.start duelPlayers active field 5 [shrinkSpell]
      | throw (IO.userError "Strike blocker fixture was rejected")
    let damage ← run strike [
      .declareAttackers active [⟨first.object, defender⟩, ⟨ordinary.object, defender⟩],
      .pass active, .pass defender,
      .declareBlockers defender [⟨strikeBlocker.object, first.object⟩],
      .cast active shrinkSpell.object first.object {} {},
      .pass active, .pass defender, .pass active, .pass defender]
    let normalHit := ScenarioAction.assignDamage active [⟨ordinary.object, .player defender, 2⟩]
    let damage ← if keywords.isEmpty then pure damage else do
      expect "Surviving first-strike blocker with no recipient: ordinary damage is illegal in first step"
        (match damage.act normalHit with | .error (.combat .invalidDamage) => true | _ => false)
      let intermediate ← run damage [.assignDamage active [], .assignDamage defender []]
      expect "Surviving first-strike blocker: empty first-strike batch still grants priority"
        (decide (intermediate.cursor = .priority ⟨active, []⟩ ∧
          intermediate.battle.seats = duelPlayers))
      run intermediate [.pass active, .pass defender]
    let hit ← run damage [normalHit, .assignDamage defender []]
    expect "Ordinary attacker deals damage in regular step; blocker with no recipient assigns none"
      (decide (hit.battle.seats = [⟨active, 20⟩, ⟨defender, 18⟩]))

  let zeroPower := { first with characteristics := { first.characteristics with power := some 0 } }
  let grantedStrike : Battlefield := { anthemField with
    printed := [zeroPower, anthem]
    effects := [{
      id := 1, timestamp := 1, source := some anthem.object,
      selector := .object zeroPower.object, changes := [.grantKeyword .firstStrike] }] }
  let pump := { shrinkSpell with effect := .changeStats (.adjustStats 2 0) }
  let lethalPlayers : List CombatPlayer := [⟨active, 20⟩, ⟨defender, 2⟩, ⟨spectator, 20⟩]
  let .ok granted := Scenario.start lethalPlayers active grantedStrike 5 [pump]
    | throw (IO.userError "Granted strike fixture was rejected")
  let enteringFirst ← run granted [
    .declareAttackers active [⟨zeroPower.object, defender⟩],
    .pass active, .pass defender, .pass spectator, .declareBlockers defender [],
    .pass active, .pass defender, .pass spectator]
  let afterConcession ← run enteringFirst [
    .assignDamage active [], .concede spectator, .assignDamage active [], .assignDamage defender [],
    .cast active pump.object zeroPower.object {} {},
    .pass active, .pass defender, .pass active, .pass defender]
  expect "Loss of first strike during assignments does not make an attacker eligible for lethal second-step damage"
    (match afterConcession.act (.assignDamage active [⟨zeroPower.object, .player defender, 2⟩]) with
      | .error (.combat .invalidDamage) => true | _ => false)
  let survived ← run afterConcession [.assignDamage active [], .assignDamage defender []]
  expect "First-strike history survives a restarted assignment round; defender survives the second step"
    (decide (survived.battle.seats = [⟨active, 20⟩, ⟨defender, 2⟩] ∧
      survived.cursor = .priority ⟨active, []⟩))

  let combatSpell : CombatSpell := {
    object := ⟨3⟩, owner := active, effect := .changeStats (.adjustStats 1 1),
    costs := {
      normal := some ⟨3, { blue := 1 }⟩,
      alternatives := [⟨1, ⟨0, {}⟩⟩], requiredAdditional := [⟨0, { green := 1 }⟩] } }
  let announce := ScenarioAction.declareAttackers active [⟨attacker.object, defender⟩]
  let cast := ScenarioAction.cast active combatSpell.object attacker.object ⟨some 1, []⟩
    { green := 1 }
  let (castExit, castResult) ← replayWire duelPlayers active duelField 4
    [announce, cast, .pass active, .pass defender] [combatSpell] [⟨active, { green := 1 }⟩]
  let castTrace ← match castResult.getObjValAs? (List Json) "events" with
    | .ok events => pure (events.filterMap fun entry => (entry.getObjVal? "event").toOption)
    | .error error => throw (IO.userError error)
  expect "CLI v6: alternate cast with required additional green -> moves through fresh identities and resolves"
    (castExit == 0 && castTrace.contains (toJson (BattleTrace.spellCast ⟨3⟩ ⟨4⟩)) &&
      castTrace.contains (toJson (BattleTrace.spellResolved ⟨4⟩ ⟨5⟩ true)))

  let secretFace : Face := {
    characteristics := { first.characteristics with name := "Hidden creature", power := some 4 } }
  let concealed : FacedPermanent := {
    printed := ⟨⟨3⟩, active, ⟨secretFace, .single⟩, .battlefield, .down Face.unnamedCreature⟩,
    turnUpCost := some ⟨0, { green := 1 }⟩ }
  let names (response : Json) : Except String (List String) := do
    let state ← response.getObjVal? "state"
    let battle ← state.getObjVal? "battle"
    let field ← battle.getObjVal? "field"
    let objects ← field.getObjValAs? (List Evaluated) "printed"
    return objects.map (·.characteristics.name)
  let (hideExit, hidden) ← replayWire duelPlayers active duelField 4 [announce] [] [] [concealed]
  expect "CLI v6: public replay prefix -> hide the underlying face definition"
    (hideExit == 0 && (match names hidden, hidden.getObjVal? "state" with
      | .ok visibleNames, .ok state =>
        visibleNames.contains "" && !visibleNames.contains "Hidden creature" &&
          (match state.getObjVal? "faces" with | .error _ => true | _ => false)
      | _, _ => false))
  let (revealExit, revealed) ← replayWire duelPlayers active duelField 4
    [announce, .turnFaceUp active ⟨3⟩ { green := 1 }] [] [⟨active, { green := 1 }⟩] [concealed]
  expect "CLI v6: paid special action -> show the front face without using the stack"
    (revealExit == 0 && (match names revealed, revealed.getObjValAs? (List Json) "events" with
      | .ok visibleNames, .ok events => visibleNames.contains "Hidden creature" && events.any (fun entry =>
        (entry.getObjVal? "event").toOption == some (toJson (BattleTrace.turnedUp ⟨3⟩)))
      | _, _ => false))

  let transforming : FacedPermanent := {
    printed := ⟨⟨3⟩, active, ⟨secretFace, .transforming { characteristics :=
      { secretFace.characteristics with name := "Transformed creature" } }⟩, .battlefield, .front⟩ }
  let transformSpell : CombatSpell := {
    object := ⟨4⟩, owner := active, effect := .transform, costs := { normal := some ⟨0, {}⟩ } }
  let (transformExit, transformed) ← replayWire duelPlayers active duelField 5
    [announce, .cast active ⟨4⟩ ⟨3⟩ {} {}, .pass active, .pass defender]
    [transformSpell] [] [transforming]
  expect "CLI v6: transforming instant -> updates face, preserving battlefield object identity"
    (transformExit == 0 && (match names transformed,
        transformed.getObjValAs? (List Json) "events" with
      | .ok visibleNames, .ok events => visibleNames.contains "Transformed creature" &&
        events.any (fun entry =>
          (entry.getObjVal? "event").toOption == some (toJson (BattleTrace.transformed ⟨3⟩)))
      | _, _ => false))

  let elf := { second with characteristics := { second.characteristics with subtypes := ["Elf"] } }
  let triggerSource (id : Nat) (controller : Seat) (symbol : String) : Evaluated :=
    { object := ⟨id⟩, controller, characteristics := { name := symbol, cardTypes := ["Artifact"] },
      text := [.whenSubtypeDies "Elf" false
        { subtype := symbol, colors := [], power := 2, toughness := 2 }] }
  let triggeredField : Battlefield := { printed := [first, elf, triggerSource 3 active "A",
    triggerSource 4 active "B", triggerSource 5 defender "C"] }
  let .ok triggered := Scenario.start duelPlayers active triggeredField 6
    | throw (IO.userError "Trigger fixture was rejected")
  let pending ← run triggered (untilDamage ++ [
    .assignDamage active [⟨attacker.object, .creature guard.object, 2⟩],
    .assignDamage defender [⟨guard.object, .creature attacker.object, 2⟩]])
  expect "Combat death triggers: multiple active-player triggers -> explicit ordering choice"
    (decide (pending.cursor = .orderTriggers active active))
  let ordered ← run pending [.orderTriggers active [1, 0]]
  let sourceId (frame : ScenarioFrame) : Option ObjectId :=
    match frame with | .trigger trigger => some trigger.source | _ => none
  expect "APNAP: nonactive player's trigger on top, then active player's explicit order"
    (decide (ordered.stack.filterMap sourceId = [⟨5⟩, ⟨3⟩, ⟨4⟩]))

  let outgoing := { anthem with controller := defender }
  let recipient := { first with object := ⟨5⟩, controller := spectator }
  let fragile := {
    fragile with
    characteristics := { fragile.characteristics with subtypes := ["Tape"] }
    text := [.whenSubtypeDies "Tape" false
        { subtype := "Mark", colors := [.black], power := 2, toughness := 2 }] }
  let waitingSpell := { rescue with object := ⟨40⟩, owner := spectator }
  let departureWithoutPass : List ScenarioAction := [
    .declareAttackers active [], .pass active, .pass defender,
    .cast spectator waitingSpell.object recipient.object {} {},
    .pass spectator, .pass active, .concede defender]
  for withTrigger in [true, false] do
    let piece := if withTrigger then fragile else { fragile with text := [] }
    let field := { anthemField with printed := [piece, outgoing, recipient] }
    let .ok rotated := Scenario.start players active field 90 [waitingSpell]
      | throw (IO.userError "Priority departure fixture was rejected")
    let continued ← run rotated departureWithoutPass
    expect "Priority holder concedes: next living seat can respond, spell does not auto-resolve"
      (decide (continued.cursor = .priority ⟨spectator, []⟩ ∧
        continued.stack.length = if withTrigger then 2 else 1) && continued.graveyard.isEmpty)
    let _ ← run continued [.pass spectator]
  let vacant ← run table [.declareAttackers active [], .pass active, .pass defender, .concede spectator]
  expect "Priority holder concedes to empty stack: combat does not advance without another pass round"
    (decide (vacant.cursor = .priority ⟨active, []⟩ ∧ vacant.battle.combat.cursor = .afterAttackers))

  let animator := { first with object := ⟨3⟩ }
  let guard := { second with object := ⟨4⟩ }
  let beneficiary := { first with object := ⟨5⟩, characteristics := {
    first.characteristics with toughness := some 1 } }
  let debuff := { outgoing with object := ⟨6⟩ }
  let layeredBattle : Battlefield := {
    printed := [first, animator, guard, beneficiary, debuff]
    effects := [
      { id := 1, timestamp := 1, source := some animator.object,
        selector := .object beneficiary.object, changes := [.adjustStats 0 1] },
      { id := 2, timestamp := 2, source := some debuff.object,
        selector := .object beneficiary.object, changes := [.adjustStats 0 (-1)] }] }
  for (life, hasSpectator) in [(2, true), (3, true), (2, false)] do
    let participants : List CombatPlayer := [⟨active, 20⟩, ⟨defender, life⟩] ++
      (if hasSpectator then [⟨spectator, 20⟩] else [])
    let passes : List ScenarioAction := [.pass active, .pass defender] ++
      (if hasSpectator then [.pass spectator] else [])
    let .ok contest := Scenario.start participants active layeredBattle 90
      | throw (IO.userError "Simultaneous SBA fixture was rejected")
    let resolved ← run contest
      ([.declareAttackers active [⟨first.object, defender⟩, ⟨animator.object, defender⟩]] ++ passes ++
        [.declareBlockers defender [⟨guard.object, animator.object⟩]] ++ passes ++
        [.assignDamage active [⟨first.object, .player defender, 2⟩,
           ⟨animator.object, .creature guard.object, 2⟩],
         .assignDamage defender [⟨guard.object, .creature animator.object, 2⟩]] ++
        (if hasSpectator then [.assignDamage spectator []] else []))
    expect "Simultaneous SBA: dead source and losing seat removed together before next check"
      (resolved.battle.field.printed.any (·.object == beneficiary.object) == (life == 2))
    unless hasSpectator do
      expect "Simultaneous SBA: terminal duel -> winner with beneficiary still present"
        (decide (resolved.cursor = .gameOver (.winner active)))
  IO.println "Passed M5 combat declaration and staged damage assignment regressions."

end Mtg.Tests.M5
