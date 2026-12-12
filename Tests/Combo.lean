import Tests.ComboFixture

namespace Mtg.Tests.M3
open Mtg.Combo
open Lean

private def check (label : String) (ok : Bool) : IO Unit :=
  unless ok do throw (IO.userError label)

private def require (result : Except Error Result) : IO Result :=
  match result with
  | .ok run => pure run
  | .error reason => throw (IO.userError s!"unexpected combo error: {reprStr reason}")

private def step (state : State) (action : Action) : IO Result :=
  require (act state action 100)

private def script (initial : State) (actions : List Action) : IO Result :=
  actions.foldlM (fun result action => do
    let next ← step result.state action
    return { next with events := result.events ++ next.events }) ⟨initial, []⟩

private def testManaAndIntervention : IO Unit := do
  let exact ← script (monolith) monolithSegment
  check "Basalt alone: a legal exact cycle" (decide (exact.state = monolith))
  let growing ← script (monolith true) monolithSegment
  check "Basalt plus Mana Reflection: fixed +3 mana, all other state unchanged"
    (decide (growing.state = { monolith true with mana := ⟨colorless 3, .empty⟩ }))
  let ready ← script (monolith false true) (monolithSegment.take 3)
  let interrupted ← step ready.state (.activate .p2 ⟨2⟩ 0 (some ⟨1⟩) .empty)
  check "Interrupt: sacrifice paid, then Seal ability above Monolith's untap"
    (decide (interrupted.state.stack.length = 2) &&
      (interrupted.state.permanent ⟨2⟩).isNone)
  let settled ← script interrupted.state [.pass .p2, .pass .p1, .pass .p1, .pass .p2]
  check "Interrupt removes Basalt; pending source reference does not relink to its fresh ID"
    (settled.state.stack.isEmpty && (settled.state.permanent ⟨1⟩).isNone &&
      decide ((settled.state.game.objectsIn (.graveyard .p1)).map GameObject.id = [⟨21⟩]))

private def testCostsAndSba : IO Unit := do
  -- Wizards' 2018-12-07 rulings distinguish paying a cost from resolving the ability.
  for withVizier in [false, true] do
    let paid ← script (druidScenario withVizier) (druidSegment.take 2)
    let some (creature, _) := paid.state.permanent ⟨1⟩
      | throw (IO.userError "Druid disappeared after the first cost")
    check "Druid ruling: while the untap ability is on the stack, Druid remains tapped and the cost is paid"
      (decide (paid.state.stack.length = 1 ∧ (⟨1⟩ : ObjectId) ∈ paid.state.tapped) &&
        GameObject.counterAmount creature .minusOne == (if withVizier then 0 else 1))
  let one ← script (druidScenario) druidSegment
  let some (creature, _) := one.state.permanent ⟨1⟩ | throw (IO.userError "first Druid cycle")
  check "Druid: first cycle has a -1/-1 counter and one mana"
    (GameObject.counterAmount creature .minusOne == 1 && one.state.mana.p1.green == 1)
  let two ← script one.state druidSegment
  check "Druid: second cost kills its own source before the untap ability resolves"
    (two.state.stack.isEmpty && (two.state.permanent ⟨1⟩).isNone &&
      two.state.mana.p1.green == 2 && two.events.contains (.stateBased [⟨1⟩]))
  let positive ← script (druidScenario true) (druidSegment ++ druidSegment)
  check "Vizier modifies a payable counter cost; supported play repeats with growing mana"
    (decide (positive.state = { druidScenario true with mana := ⟨{ green := 2 }, .empty⟩ }))
  let prevention : Profile := {
    definitionId := "prevent all"
    kinds := [.enchantment]
    replacements := [.preventDamageToController] }
  let start := scenario [doll, pariah, prevention]
    [permanent 1 .p1 doll, permanent 2 .p1 pariah, permanent 3 .p1 prevention]
  let entered ← script start dollStart
  let pending ← script entered.state dollSegment
  let refs : List RuleRef := [⟨⟨2⟩, 0⟩, ⟨⟨3⟩, 0⟩]
  check "Affected player chooses between prevention and Pariah"
    (pending.events.contains (.choice (.replacement .p1 refs)))
  let prevented ← step pending.state (.chooseReplacement .p1 ⟨⟨3⟩, 0⟩)
  check "Prevention commits no damage or new trigger"
    (prevented.state.stack.isEmpty && prevented.state.marked ⟨1⟩ == 1 &&
      prevented.state.game.life.playerOneLife == 20)
  let redirected ← step pending.state (.chooseReplacement .p1 ⟨⟨2⟩, 0⟩)
  check "Redirected damage creates a trigger; the previously applicable prevention no longer applies"
    (redirected.state.stack.length == 1 && redirected.state.marked ⟨1⟩ == 2)

private def testMandatoryAndResume : IO Unit := do
  let entered ← script dollScenario dollStart
  let repeated ← script entered.state (dollSegment ++ dollSegment)
  check "Stuffy Doll plus Pariah: repeated mandatory trigger, +2 marked damage, no loss"
    (decide (repeated.state = { entered.state with damage := [⟨⟨1⟩, 3⟩] }) &&
      repeated.state.stack.length == 1)
  let start ← require (act dollScenario (.activate .p1 ⟨1⟩ 0 none .empty) 0)
  let next ← require (advance start.state 1)
  let endRun ← require (advance next.state 100)
  let straight ← step dollScenario (.activate .p1 ⟨1⟩ 0 none .empty)
  check "Interrupted automatic budget resumes with identical state and trace"
    (decide (straight.state = endRun.state ∧
      straight.events = start.events ++ next.events ++ endRun.events))

private def testComposition : IO Unit := do
  let token : Profile := {
    definitionId := "Test creature token", kinds := [.creature], baseToughness := some 1, token := true }
  let maker : Profile := {
    definitionId := "Test maker"
    kinds := [.artifact]
    activated := [
      { effects := [
        instruction (.life .controller (.loseLife 21)),
        instruction (.createToken token.definitionId),
        instruction (.life .controller (.gainLife 22))] },
      { effects := [
        { effect := .removeCounters .target .plusOne 1, condition := .hasCounters .target .plusOne 1 },
        instruction (.move .target .exile)]
        target := .permanent [.creature] }] }
  let watcher : Profile := {
    definitionId := "Test watcher"
    kinds := [.creature]
    baseToughness := some 2
    triggered := [
      { event := .otherCreatureEnters,
        effects := [{ effect := .life .controller (.gainLife 3), optional := true }] },
      { event := .otherCreatureEnters, effects := [instruction (.putCounters .source .plusOne 1)] }] }
  let opposing : Profile := {
    definitionId := "Test opponent watcher"
    kinds := [.enchantment]
    triggered := [{
      event := .otherCreatureEnters
      effects := [instruction (.life .opponent (.loseLife 4))] }] }
  let state := scenario [maker, watcher, opposing, token]
    [permanent 1 .p1 maker, permanent 2 .p1 watcher, permanent 3 .p2 opposing]
  let pending ← script state [.activate .p1 ⟨1⟩ 0 none .empty, .pass .p1, .pass .p2]
  check "Resolve compositional effect completely before SBA and offer active trigger ordering"
    (pending.state.game.life.playerOneLife == 21 && pending.state.creature ⟨20⟩ &&
      pending.state.summoningSick == [⟨20⟩] &&
      pending.events.contains (.choice (.orderTriggers .p1 2)))
  match act pending.state (.orderTriggers .p1 [1, 1]) 5 with
  | .error .invalidChoice => pure ()
  | _ => throw (IO.userError "duplicate trigger indices accepted")
  let stacked ← step pending.state (.orderTriggers .p1 [1, 0])
  check "APNAP: nonactive trigger is on top of ordered active triggers"
    (decide (stacked.state.stack.map (fun f => f.context.controller) = [.p2, .p1, .p1]))
  let optional ← script stacked.state [.pass .p1, .pass .p2, .pass .p1, .pass .p2]
  check "Resolution of a may ability pauses without giving priority"
    (optional.state.game.life.playerOneLife == 17 && decide (optional.state.cursor.status = .choiceRequired))
  let chosen ← step optional.state (.chooseOptional .p1 true)
  let final ← script chosen.state [.pass .p1, .pass .p2]
  let some (buffed, _) := final.state.permanent ⟨2⟩ | throw (IO.userError "missing watcher")
  check "Ordered choice and counter trigger resolve over separate priority windows"
    (final.state.game.life.playerOneLife == 20 && final.state.stack.isEmpty &&
      GameObject.counterAmount buffed .plusOne == 1)
  let exiled ← script final.state [.activate .p1 ⟨1⟩ 1 (some ⟨20⟩) .empty, .pass .p1, .pass .p2]
  check "Token exiled with fresh object then ceases on SBA; failed guard causes no counter event"
    (exiled.state.game.objectsIn .exile |>.isEmpty)
  check "Token SBA trace identifies the fresh moved object"
    (exiled.events.contains (.stateBased [⟨21⟩]) &&
      !exiled.events.any (fun event => match event with
        | .proposed (.counters ..) => true | _ => false))
  let removed ← script exiled.state [.activate .p1 ⟨1⟩ 1 (some ⟨2⟩) .empty, .pass .p1, .pass .p2]
  check "Satisfied guard removes counter before exile and fresh ID"
    (removed.events.contains (.committed (.counters ⟨2⟩ .plusOne 1 true) none) &&
      decide ((removed.state.game.objectsIn .exile).map GameObject.id = [⟨22⟩]))

private def decode (value : Except String α) : IO α :=
  match value with
  | .ok parsed => pure parsed
  | .error reason => throw (IO.userError reason)

private def cli (input : String) : IO (UInt32 × Json) := do
  let result ← IO.Process.output { cmd := ".lake/build/bin/mtg" } (some input)
  return (result.exitCode, ← decode (Json.parse result.stdout))

private def wireRequest (state : State) (fuel : Nat) (action : Option Action := none) : String :=
  let fields := [("version", toJson (4 : Nat)), ("state", toJson state), ("fuel", toJson fuel)]
  (Json.mkObj (match action with
    | none => ("operation", toJson "advance") :: fields
    | some a => ("operation", toJson "act") :: ("action", toJson a) :: fields)).compress

private def testProtocol : IO Unit := do
  let (exit, response) ← cli (← IO.FS.readFile "examples/combo-mana.json")
  let state ← decode (response.getObjValAs? State "state")
  let status ← decode (response.getObjValAs? Status "status")
  check "v4 actual process returns suspended before resolving mana activation"
    (exit == 0 && decide (status = .suspended ∧ state.mana.p1.colorless = 0))
  let (resumed, result) ← cli (wireRequest state 100)
  let stable ← decode (result.getObjValAs? State "state")
  let endStatus ← decode (result.getObjValAs? Status "status")
  let events ← decode (result.getObjValAs? (List Json) "events")
  check "v4 actual process resumes and reports rule-linked replacement and six mana without stack"
    (resumed == 0 && decide (endStatus = .inputRequired ∧ stable.mana.p1.colorless = 6 ∧
      stable.tapped = [⟨1⟩] ∧ stable.stack = []) &&
      events.any (fun trace => match trace.getObjValAs? (List String) "rules" with
        | .ok refs => refs.contains "614.5" | _ => false))
  let (rejected, error) ← cli (wireRequest stable 5 (some (.pass .p2)))
  let code ← decode (error.getObjValAs? String "code")
  check "v4 wrong actor returns error and no partial state"
    (rejected == 1 && code == "wrong_player" &&
      (match error.getObjVal? "state" with | .error _ => true | _ => false))

private def wireAct (state : State) (action : Action) (expected : Status := .inputRequired)
    (fuel : Nat := 100) : IO (State × List Trace) := do
  let (exit, response) ← cli (wireRequest state fuel (some action))
  let status ← decode (response.getObjValAs? Status "status")
  check s!"v4 CLI expected {reprStr expected}, got {response.compress}"
    (exit == 0 && decide (status = expected))
  let wrapped ← decode (response.getObjValAs? (List Json) "events")
  let traces ← wrapped.mapM fun event => decode (event.getObjValAs? Trace "event")
  return (← decode (response.getObjValAs? State "state"), traces)

private def testDeathContext : IO Unit := do
  let dies : Profile := {
    definitionId := "Test own-death abilities"
    kinds := [.creature]
    baseToughness := some 2
    activated := [
      { effects := [instruction (.life .controller (.gainLife 1))], cost := { sacrifice := true } }]
    triggered := [
      { event := .sourceDies, effects := [instruction (.move .source .exile)] },
      { event := .sourceDies, effects := [
        { effect := .life .controller (.gainLife 3), condition := .hasCounters .source .plusOne 1 },
        instruction (.move .source .ownerHand)] }] }
  let source := { permanent 1 .p1 dies with counters := [⟨"+1/+1", 1⟩] }
  let start := scenario [dies] [source]
  let (ordering, _) ← wireAct start (.activate .p1 ⟨1⟩ 0 none .empty) .choiceRequired
  let (stacked, _) ← wireAct ordering (.orderTriggers .p1 [0, 1])
  let (handoff, _) ← wireAct stacked (.pass .p1)
  let (returned, _) ← wireAct handoff (.pass .p2)
  check "Own-death trigger uses pre-sacrifice counters and moves the precise graveyard object"
    (returned.game.life.playerOneLife == 23 &&
      decide ((returned.game.objectsIn (.hand .p1)).map GameObject.id = [⟨21⟩]))
  let (next, _) ← wireAct returned (.pass .p1)
  let (stayed, _) ← wireAct next (.pass .p2)
  check "Another death trigger cannot follow the card after its graveyard object leaves"
    (stayed.game.objectsIn .exile |>.isEmpty)
  check "Death trigger reference exception did not change the original physical or current hand ID"
    (decide ((stayed.game.objectsIn (.hand .p1)).map
      (fun object => (object.id, object.card.id)) = [(⟨21⟩, ⟨101⟩)]))

private def testActivationBoundary : IO Unit := do
  let prepared ← script (monolith false true) (monolithSegment.take 3)
  let interrupt := Action.activate .p2 ⟨2⟩ 0 (some ⟨1⟩) .empty
  let (announced, announcedTrace) ← wireAct prepared.state interrupt .suspended 0
  let some frame := announced.stack.head? | throw (IO.userError "missing announced Seal frame")
  check "At zero fuel Seal is on stack, sacrifice remains pending without priority"
    (decide (announced.stack = frame :: prepared.state.stack ∧
      frame.origin = .activated "Seal of Cleansing" 0 ∧
      announcedTrace = [.activated frame, .putOnStack frame]) &&
      (announced.permanent ⟨2⟩).isSome)
  let (paid, paidTrace) ← wireAct prepared.state interrupt .suspended 1
  check "One-tick Seal request places its frame before committing sacrifice"
    (decide (paid.stack = announced.stack) && (paid.permanent ⟨2⟩).isNone &&
      (match paidTrace with
      | [.activated _, .putOnStack placed, .proposed (.move ..), .committed (.move ..) (some _)] =>
        (Trace.rules (.putOnStack placed)).contains "602.2a"
      | _ => false))
  let resumed ← require (advance paid 100)
  let straight ← step prepared.state interrupt
  check "Splitting the activation exactly at the sacrifice preserves resulting state and trace"
    (decide (resumed.state = straight.state ∧
      paidTrace ++ resumed.events = straight.events))

def runComboTests : IO Unit := do
  testManaAndIntervention
  testCostsAndSba
  testMandatoryAndResume
  testComposition
  testProtocol
  testDeathContext
  testActivationBoundary
  IO.println "Passed M3 card fixtures, replacements, APNAP, stack, SBA, and actual v4 CLI regressions."

end Mtg.Tests.M3
