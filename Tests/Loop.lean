import Tests.ComboFixture

namespace Mtg.Tests.M4
open Mtg.Combo Mtg.Loop
open Mtg.Tests.M3 (monolith colorless monolithSegment druidScenario druidSegment dollScenario dollStart
  dollSegment doll pariah cleansingSeal permanent scenario instruction)
open Lean

private def expect (label : String) (condition : Bool) : IO Unit :=
  unless condition do throw (IO.userError label)

private def must (result : Except Stop α) : IO α :=
  match result with
  | .ok value => pure value
  | .error reason => throw (IO.userError s!"Unexpected M4 stop: {reprStr reason}")

private def stops (result : Except Stop α) (expected : Stop) : Bool :=
  match result with
  | .error reason => decide (reason = expected)
  | .ok _ => false

private def budget : Budget := ⟨100, 100⟩

private def testMonolith : IO Unit := do
  let exactState := monolith
  let repeated := analyze exactState monolithSegment budget
  expect "Basalt: voluntary exact repeat with both priority holders, not a draw"
    (decide (repeated.classification = .voluntary ∧ repeated.recurrence = some .exact ∧
      repeated.decisions.map Decision.actor = [.p1, .p1, .p1, .p2] ∧ repeated.outcome = none))
  let huge : Proposal := ⟨.p1, monolithSegment, 1000000⟩
  let skipped ← must (takeShortcut exactState huge (.accept .p2) ⟨100, 4⟩)
  expect "Basalt exact shortcut returns the same full state without replaying a million rounds"
    (decide (skipped = .taken exactState 1000000))
  let reflection := monolith true
  let grows := analyze reflection monolithSegment budget
  expect "Basalt plus Reflection: certified fixed +3 colorless, never a terminal result"
    (decide (grows.classification = .voluntary ∧ grows.outcome = none ∧
      grows.recurrence = some (.additive (.mana ⟨colorless 3, .empty⟩))))
  let fast ← must (takeShortcut reflection { huge with rounds := 7 } (.accept .p2) ⟨100, 4⟩)
  let slow ← must (repeatState reflection budget.automatic monolithSegment 7)
  expect "Mana jump agrees with seven actual rounds in every state field"
    (decide (fast = .taken slow 7 ∧ slow.mana.p1.colorless = 21))
  let many ← must (takeShortcut reflection huge (.accept .p2) ⟨100, 4⟩)
  expect "Mana jump scales the verified delta rather than outputting an infinite resource"
    (decide (many = .taken { reflection with mana := ⟨colorless 3000000, .empty⟩ } 1000000))

private def testForced : IO Unit := do
  let entered ← must (replayState dollScenario budget.automatic dollStart)
  let forced := analyze entered dollSegment budget
  expect "Stuffy Doll and Pariah: only verified mandatory recurrence produces a draw"
    (decide (forced.classification = .mandatory ∧ forced.outcome = some .draw ∧
      forced.recurrence = some (.additive (.damage ⟨1⟩ 1))) &&
      forced.rules.contains "733.4")
  let repeated ← must (repeatState entered budget.automatic dollSegment 8)
  let checked ← must (certify entered budget.automatic dollSegment)
  expect "Mandatory damage is real accumulated damage, not erased for the certificate"
    (decide (repeated = checked.recurrence.jump entered 8 ∧ repeated.marked ⟨1⟩ = 9))
  let choice : Profile := {
    definitionId := "Test competing prevention"
    kinds := [.enchantment]
    replacements := [.preventDamageToController] }
  let board := scenario [doll, pariah, choice]
    [permanent 1 .p1 doll, permanent 2 .p1 pariah, permanent 3 .p1 choice]
  let prompt ← must (replayState board budget.automatic dollStart)
  let stopped := analyze prompt dollSegment budget
  expect "A pending decision cannot provide mandatory evidence or declare a draw"
    (decide (stopped.classification = .notShortcuttable ∧ stopped.reason = some .pendingChoice ∧
      stopped.outcome = none))
  let noTime := analyze entered dollSegment ⟨0, 100⟩
  let noActions := analyze entered dollSegment ⟨100, 0⟩
  expect "Even a real mandatory loop does not draw on either exhausted budget"
    (decide (noTime.classification = .suspended ∧ noTime.reason = some .automaticBudget ∧
      noTime.outcome = none ∧ noActions.classification = .suspended ∧ noActions.outcome = none))

private def testFiniteAndUnsupported : IO Unit := do
  let druid := druidScenario
  let noProof := analyze druid druidSegment budget
  let two := analyze druid druidSegment budget (some 2)
  let three := analyze druid druidSegment budget (some 3)
  expect "Druid terminates: two explicitly verified rounds are not an unbounded certificate"
    (decide (noProof.classification = .unknown ∧ noProof.reason = some .noInvariant ∧
      two.classification = .bounded ∧ two.verifiedRounds = 2 ∧ two.recurrence = none ∧
      three.classification = .unknown ∧ three.reason = some (.illegalAction .illegalAbility) ∧
      three.outcome = none))
  let fragile : Profile := {
    definitionId := "Test marked creature"
    kinds := [.creature]
    baseToughness := some 3
    activated := [{ effects := [instruction (.damage (.permanent .source) 1)] }] }
  let marked := { scenario [fragile] [permanent 1 .p1 fragile] with damage := [⟨⟨1⟩, 1⟩] }
  let hit := [.activate .p1 ⟨1⟩ 0 none .empty, .pass .p1, .pass .p2]
  let fragileReport := analyze marked hit budget
  let died ← must (repeatState marked budget.automatic hit 2)
  expect "One positive sample is not a proof: lethal damage on a destructible creature stays observable"
    (decide (fragileReport.classification = .unknown ∧ fragileReport.reason = some .noInvariant ∧
      fragileReport.outcome = none) && (died.permanent ⟨1⟩).isNone)
  let tick : Profile := {
    definitionId := "Test inert ability"
    kinds := [.artifact]
    activated := [{ effects := [instruction (.life .controller (.gainLife 0))] }] }
  let paired := scenario [tick] [permanent 1 .p1 tick, permanent 2 .p2 tick]
  let fragmented := [.activate .p1 ⟨1⟩ 0 none .empty, .pass .p1, .activate .p2 ⟨2⟩ 0 none .empty,
    .pass .p2, .pass .p1, .pass .p1, .pass .p2]
  let rejected := analyze paired fragmented budget
  expect "A two-actor exact repetition is not treated as a mandatory draw or single-actor shortcut"
    (decide (rejected.classification = .notShortcuttable ∧ rejected.recurrence = some .exact ∧
      rejected.outcome = none))

private def testIntervention : IO Unit := do
  let s := monolith false true
  let p : Proposal := ⟨.p1, monolithSegment, 40⟩
  let answer := Response.shorten .p2 17 3
  let earlier ← must (takeShortcut s p answer ⟨100, 4⟩)
  let .intervene checkpoint decision completed index := earlier |
    throw (IO.userError "Expected shortened shortcut, not acceptance")
  let beforePass ← must (replayState (← must (repeatState s 100 monolithSegment 17))
    100 (monolithSegment.take 3))
  expect "Opponent may name their earlier priority without naming their new action yet"
    (decide (checkpoint = beforePass ∧ completed = 17 ∧ index = 3 ∧
      decision = ⟨.p2, .pass .p2⟩))
  expect "Wrong stopping player, out-of-range round and same action cannot execute a shortcut"
    (stops (takeShortcut s p (.shorten .p2 0 1) budget) .invalidResponse &&
      stops (takeShortcut s p (.shorten .p2 40 3) budget) .invalidResponse &&
      stops (takeShortcut s p (.accept .p1) budget) .invalidResponse &&
      stops (performIntervention s p answer (.pass .p2) budget) .invalidResponse)
  let interrupted ← must (performIntervention s p answer (.activate .p2 ⟨2⟩ 0 (some ⟨1⟩) .empty) budget)
  let settled ← must (replayState interrupted.state 100 [.pass .p2, .pass .p1, .pass .p1, .pass .p2])
  expect "Seal responds at the shortened priority checkpoint and breaks the repeat"
    (decide (interrupted.state.stack.length = 2) && (settled.permanent ⟨1⟩).isNone)

private def decode (value : Except String α) : IO α :=
  match value with
  | .ok parsed => pure parsed
  | .error reason => throw (IO.userError reason)

private def wire (operation : String) (state : State) (limit : Budget)
    (fields : List (String × Json)) : IO (UInt32 × Json) := do
  let request := Json.mkObj ([("version", toJson (5 : Nat)), ("operation", toJson operation),
    ("state", toJson state), ("budget", toJson limit)] ++ fields)
  let output ← IO.Process.output { cmd := ".lake/build/bin/mtg" } (some request.compress)
  return (output.exitCode, ← decode (Json.parse output.stdout))

private def testWire : IO Unit := do
  let manaExample ← decode (Json.parse (← IO.FS.readFile "examples/combo-mana.json"))
  let s ← decode (manaExample.getObjValAs? State "state")
  let actions := [("actions", toJson monolithSegment)]
  let (exit, analyzed) ← wire "analyze" s budget actions
  let report ← decode (analyzed.getObjValAs? Analysis "analysis")
  expect "v5 actual process reports the supported additive mana certificate"
    (exit == 0 && decide (report.classification = .voluntary ∧
      report.recurrence = some (.additive (.mana ⟨colorless 3, .empty⟩))))
  let (lowExit, waiting) ← wire "analyze" s ⟨0, 4⟩ actions
  let waitingReport ← decode (waiting.getObjValAs? Analysis "analysis")
  expect "v5 zero fuel returns suspended without an outcome"
    (lowExit == 0 && decide (waitingReport.classification = .suspended ∧ waitingReport.outcome = none))
  let p : Proposal := ⟨.p1, monolithSegment, 10⟩
  let (takenExit, taken) ← wire "shortcut" s ⟨100, 4⟩
    [("proposal", toJson p), ("response", toJson (Response.accept .p2))]
  let takenStatus ← decode (taken.getObjValAs? String "status")
  let final ← decode (taken.getObjValAs? State "state")
  expect "v5 actual accepted shortcut executes ten rounds for thirty mana"
    (takenExit == 0 && takenStatus == "taken" && final.mana.p1.colorless == 30)
  let changed := monolith false true
  let prefixFields := [("proposal", toJson p), ("response", toJson (Response.shorten .p2 5 3))]
  let (shortExit, shortened) ← wire "shortcut" changed ⟨100, 4⟩ prefixFields
  let shortStatus ← decode (shortened.getObjValAs? String "status")
  let pending ← decode (shortened.getObjValAs? Decision "decision")
  expect "v5 raw shortened response requires a different choice"
    (shortExit == 0 && shortStatus == "interventionRequired" && decide (pending.action = .pass .p2))
  let (sameExit, reiterate) ← wire "intervene" changed ⟨100, 4⟩
    (prefixFields ++ [("action", toJson (Action.pass .p2))])
  let code ← decode (reiterate.getObjValAs? String "code")
  expect "v5 rejects repetition of the original action after shortening"
    (sameExit == 1 && code == "shortcut_rejected")
  let entered ← must (replayState dollScenario 100 dollStart)
  let (forcedExit, mandatory) ← wire "analyze" entered budget [("actions", toJson dollSegment)]
  let forced ← decode (mandatory.getObjValAs? Analysis "analysis")
  expect "v5 mandatory result names the official rule and draw only after certification"
    (forcedExit == 0 && decide (forced.classification = .mandatory ∧ forced.outcome = some .draw) &&
      !forced.interventionPending && forced.rules.contains "104.4b")
  let unopposed : Proposal := ⟨.p1, dollSegment, 2⟩
  for response in [Response.accept .p2, Response.shorten .p2 0 1] do
    let (drawExit, adjudicated) ← wire "shortcut" entered budget
      [("proposal", toJson unopposed), ("response", toJson response)]
    let status ← decode (adjudicated.getObjValAs? String "status")
    let outcome ← decode (adjudicated.getObjValAs? Mtg.Play.Outcome "outcome")
    let noState := match adjudicated.getObjVal? "state" with | .error _ => true | _ => false
    expect "An unopposed mandatory chain stays terminal at both shortcut boundaries"
      (drawExit == 0 && status == "gameOver" && decide (outcome = .draw) && noState)

private def testMandatoryIntervention : IO Unit := do
  let start := scenario [doll, pariah, cleansingSeal]
    [permanent 1 .p1 doll, permanent 2 .p1 pariah, permanent 3 .p2 cleansingSeal]
  let ready ← must (replayState start 100 dollStart)
  let (exit, response) ← wire "analyze" ready budget [("actions", toJson dollSegment)]
  let report ← decode (response.getObjValAs? Analysis "analysis")
  expect "Mandatory pass path is certified, but the available opponent intervention defers outcome"
    (exit == 0 && report.interventionPending && decide (report.classification = .mandatory ∧
      report.outcome = none ∧ report.recurrence = some (.additive (.damage ⟨1⟩ 1))))
  let p : Proposal := ⟨.p1, dollSegment, 2⟩
  let proposal := [("proposal", toJson p)]
  let decline := fun actor confirm => proposal ++
    [("response", toJson (Response.declineIntervention actor confirm))]
  let (denied, _) ← wire "shortcut" ready budget (decline .p2 false)
  let (self, _) ← wire "shortcut" ready budget (decline .p1 true)
  expect "A one-sided declaration cannot end the game" (denied == 1 && self == 1)
  let (accepted, finite) ← wire "shortcut" ready budget
    (proposal ++ [("response", toJson (Response.accept .p2))])
  let finiteStatus ← decode (finite.getObjValAs? String "status")
  let later ← decode (finite.getObjValAs? State "state")
  expect "Agreeing to a finite number of passes does not decline all later intervention"
    (accepted == 0 && finiteStatus == "taken" && later.marked ⟨1⟩ == 3)
  let (confirmed, draw) ← wire "shortcut" ready budget (decline .p2 true)
  let drawStatus ← decode (draw.getObjValAs? String "status")
  let outcome ← decode (draw.getObjValAs? Mtg.Play.Outcome "outcome")
  expect "Both players may expressly decline, yielding the mandatory draw without using Seal"
    (confirmed == 0 && drawStatus == "gameOver" && decide (outcome = .draw))
  let shortened := proposal ++ [("response", toJson (Response.shorten .p2 0 1))]
  let (shortenedExit, pending) ← wire "shortcut" ready budget shortened
  let shortStatus ← decode (pending.getObjValAs? String "status")
  let decision ← decode (pending.getObjValAs? Decision "decision")
  expect "P2 may shorten at their first pass without declaring the action yet"
    (shortenedExit == 0 && shortStatus == "interventionRequired" &&
      decide (decision = ⟨.p2, .pass .p2⟩))
  let (intervenedExit, intervened) ← wire "intervene" ready budget
    (shortened ++ [("action", toJson (Action.activate .p2 ⟨3⟩ 0 (some ⟨2⟩) .empty))])
  let interrupted ← decode (intervened.getObjValAs? State "state")
  let result ← must (replayState interrupted 100 [.pass .p2, .pass .p1, .pass .p1, .pass .p2])
  expect "Seal destroys Pariah; the last Doll trigger resolves, play continues at 19–20"
    (intervenedExit == 0 && decide (result.game.life = ⟨19, 20⟩ ∧
      result.stack = [] ∧ result.cursor = .priority .p1 false) &&
      (result.permanent ⟨1⟩).isSome && (result.permanent ⟨2⟩).isNone)

def runLoopTests : IO Unit := do
  testMonolith
  testForced
  testFiniteAndUnsupported
  testIntervention
  testWire
  testMandatoryIntervention
  IO.println "Passed M4 exact/additive, forced/bounded/suspended, intervention and actual v5 CLI regressions."

end Mtg.Tests.M4
