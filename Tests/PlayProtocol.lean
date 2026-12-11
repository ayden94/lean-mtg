import Tests.PlayTurn
import Tests.PlayStack

namespace Mtg.Tests.M2
open Lean Mtg.Play

private def decode (label : String) (result : Except String α) : IO α :=
  match result with
  | .ok parsed => pure parsed
  | .error reason => throw (IO.userError s!"{label}: {reason}")

private def runCli (input : String) : IO (UInt32 × Json) := do
  let result ← IO.Process.output { cmd := ".lake/build/bin/mtg" } (some input)
  let response ← decode "v3 CLI JSON" (Json.parse result.stdout)
  return (result.exitCode, response)

private def success (input : String) (expected : RunStatus) : IO Json := do
  let (exitCode, response) ← runCli input
  let status ← decode "status" (response.getObjValAs? RunStatus "status")
  let version ← decode "version" (response.getObjValAs? Nat "version")
  assertTrue s!"Expected v3 {reprStr expected}, got {response.compress}"
    (exitCode == 0 && version == 3 && decide (status = expected))
  return response

private def request (state : PlayState) (fuel : Nat) (action : Option PlayAction) : Json :=
  let common := [("version", toJson (3 : Nat)), ("state", toJson state), ("fuel", toJson fuel)]
  match action with
  | none => Json.mkObj (("operation", toJson "advance") :: common)
  | some act => Json.mkObj (("operation", toJson "act") :: ("action", toJson act) :: common)

private def stateOf (response : Json) : IO PlayState :=
  decode "play state" (response.getObjValAs? PlayState "state")

private def traceOf (response : Json) : IO (List TraceEvent) := do
  let wrapped ← decode "trace" (response.getObjValAs? (List Json) "events")
  wrapped.mapM fun event => decode "trace event" (event.getObjValAs? TraceEvent "event")

private def assertError (label : String) (input : Json) (expectedCode : String) : IO Unit := do
  let (exitCode, response) ← runCli input.compress
  let code ← decode "error code" (response.getObjValAs? String "code")
  let status ← decode "error status" (response.getObjValAs? String "status")
  let version ← decode "error version" (response.getObjValAs? Nat "version")
  let noState := match response.getObjVal? "state" with | .error _ => true | _ => false
  assertTrue s!"{label}: expected {expectedCode}, got {response.compress}"
    (exitCode == 1 && code == expectedCode && status == "error" && version == 3 && noState)

private def testExample : IO Unit := do
  let input ← IO.FS.readFile "examples/play-cast.json"
  let pending ← success input .choiceRequired
  let choice ← stateOf pending
  let choiceTrace ← traceOf pending
  assertTrue "v3 wire: cast request -> pending choice, original hand unchanged"
    (decide (choice.cursor = .chooseCast .p1 ⟨1⟩ false ∧ idsIn choice (.hand .p1) = [1] ∧
      choiceTrace = [.castChoiceRequested .p1 ⟨1⟩]))
  assertError "v3 wire: wrong target"
    (request choice 8 (some (.commitCast .p1 (some .p1) ManaPool.empty))) "illegal_target"
  let cast ← success (request choice 8 (some (.commitCast .p1 (some .p2) ManaPool.empty))).compress
    .inputRequired
  let castState ← stateOf cast
  assertTrue "v3 wire: committed cast -> fresh stack object"
    (decide (idsIn castState .stack = [2] ∧ castState.cursor = .priority .p1 false))
  let opponent ← success (request castState 8 (some (.pass .p1))).compress .inputRequired
  let p2 ← stateOf opponent
  let suspended ← success (request p2 0 (some (.pass .p2))).compress .suspended
  let pendingResolution ← stateOf suspended
  assertTrue "v3 wire: no fuel -> resumable unresolved stack"
    (decide (pendingResolution.cursor = .resolveTop ∧ pendingResolution.game.life.playerTwoLife = 3))
  let resolved ← success (request pendingResolution 1 none).compress .suspended
  let checkedPending ← stateOf resolved
  assertTrue "v3 wire: resolved lethal spell -> SBA pending, not priority"
    (decide (checkedPending.cursor = .checkSba .p1 false ∧
      checkedPending.game.life.playerTwoLife = -1 ∧ idsIn checkedPending (.graveyard .p1) = [3]))
  let ended ← success (request checkedPending 1 none).compress .gameOver
  let terminal ← stateOf ended
  let endingTrace ← traceOf ended
  let wrapped ← decode "rule-linked trace" (ended.getObjValAs? (List Json) "events")
  assertTrue "v3 wire: terminal SBA -> winner and rule-linked event"
    (decide (terminal.cursor = .gameOver (.winner .p1) ∧
      endingTrace = [.sbaChecked (some (.winner .p1)), .gameEnded (.winner .p1)]) &&
      (wrapped.any fun event =>
        match event.getObjValAs? (List String) "rules" with
        | .ok refs => refs.contains "704.5a"
        | .error _ => false))

private def testWireBoundaries : IO Unit := do
  let roundtrip ← success (request fixture 0 none).compress .inputRequired
  let state ← stateOf roundtrip
  let trace ← traceOf roundtrip
  assertTrue "v3 wire: snapshot roundtrip at input -> state and empty trace preserved"
    (decide (state = fixture ∧ trace = []))
  let invalid := { fixture with turn := { fixture.turn with step := .untap } }
  let cases := [
    ("invalid state", request invalid 1 none, "invalid_state"),
    ("wrong player", request fixture 8 (some (.pass .p2)), "wrong_player"),
    ("missing object", request fixture 8 (some (.requestCast .p1 ⟨99⟩)), "object_not_found"),
    ("illegal mana", request fixture 8 (some (.activateMana .p1 ⟨6⟩)), "illegal_mana"),
    ("wrong cursor", request fixture 8 (some (.commitCast .p1 none ManaPool.empty)), "wrong_cursor"),
    ("unsupported action", Json.mkObj [("version", toJson (3 : Nat)), ("operation", toJson "act"),
      ("state", toJson fixture), ("fuel", toJson (8 : Nat)),
      ("action", json% {"type": "attack", "player": "p1"})], "invalid_request"),
    ("negative fuel", Json.mkObj [("version", toJson (3 : Nat)), ("operation", toJson "advance"),
      ("state", toJson fixture), ("fuel", toJson (-1 : Int))], "invalid_request")]
  for (label, input, code) in cases do assertError s!"v3: {label}" input code

private def testSnapshotAdmission : IO Unit := do
  let drawing := { fixture with turn := { fixture.turn with step := .draw }, cursor := .beginStep }
  let emptyLibrary := { drawing with
    game := { drawing.game with
      objects := drawing.game.objects.filter fun object => decide (object.zone ≠ .library .p1) } }
  let failure := { emptyLibrary with failedDraw := some .p1, cursor := .checkSba .p1 false }
  let stackedObjects : List GameObject := failure.game.objects.map fun object =>
    if object.id = ⟨2⟩ then { object with zone := .stack, controller := some .p1 } else object
  let stackedFailure : PlayState := { failure with
    game := { failure.game with objects := stackedObjects }
    stack := [⟨⟨2⟩, some .p2⟩] }
  let invalidFailures := [
    ("failed draw outside draw step", { failure with turn := fixture.turn }),
    ("failed draw with nonempty library", { drawing with failedDraw := some .p1, cursor := .checkSba .p1 false }),
    ("failed draw of nonactive player", { failure with failedDraw := some .p2 }),
    ("failed draw pending wrong player", { failure with cursor := .checkSba .p2 false }),
    ("failed draw pending passed priority", { failure with cursor := .checkSba .p1 true }),
    ("failed draw before draw attempt", { failure with cursor := .beginStep }),
    ("failed draw with incorrect terminal outcome", { failure with cursor := .gameOver (.winner .p1) }),
    ("failed draw with nonempty mana", { failure with mana := ⟨blackCost, ManaPool.empty⟩ }),
    ("failed draw with nonempty stack", stackedFailure)]
  for (label, state) in invalidFailures do
    assertError label (request state 1 none) "invalid_state"
  let failed ← success (request emptyLibrary 1 none).compress .suspended
  let pending ← stateOf failed
  let failedTrace ← traceOf failed
  assertTrue "v3: empty draw produces the valid suspended failure"
    (decide (pending = failure ∧ failedTrace = [.stepBegan 2 .draw, .drawFailed .p1]))
  let ended ← success (request pending 1 none).compress .gameOver
  let terminal ← stateOf ended
  assertTrue "v3: genuine empty draw awards the other player a win"
    (decide (terminal.cursor = .gameOver (.winner .p2)))
  let replayed ← success (request terminal 1 none).compress .gameOver
  let replayedState ← stateOf replayed
  let replayedTrace ← traceOf replayed
  assertTrue "v3: genuine empty-draw terminal snapshot stays valid"
    (decide (replayedState = terminal ∧ replayedTrace = []))
  let untapping := { fixture with
    turn := { fixture.turn with step := .untap }
    cursor := .beginStep
    tapped := [⟨4⟩] }
  let stunnedObjects : List GameObject := untapping.game.objects.map fun object =>
    if object.id = ⟨4⟩ then { object with counters := [⟨"stun", 1⟩] } else object
  let stunned : PlayState := { untapping with game := { untapping.game with objects := stunnedObjects } }
  assertTrue "Stun counter snapshot remains structurally valid M1 state"
    (decide stunned.game.WellFormed)
  assertError "v3: unsupported stun counter on tapped land"
    (request stunned 1 none) "invalid_state"
  let untapped ← success (request untapping 3 none).compress .inputRequired
  let upkeep ← stateOf untapped
  assertTrue "v3: ordinary tapped land untaps for active player"
    (decide (upkeep.tapped = [] ∧ upkeep.turn.step = .upkeep))
  let mana ← success (request upkeep 3 (some (.activateMana .p1 ⟨4⟩))).compress .inputRequired
  let withMana ← stateOf mana
  assertTrue "v3: ordinary untapped basic land can produce mana"
    (decide (withMana.mana.p1 = blackCost))

def runPlayTests : IO Unit := do
  runTurnTests
  runStackTests
  testExample
  testWireBoundaries
  testSnapshotAdmission
  IO.println "Passed M2 v3 CLI cast/resume/SBA example, wire roundtrip and 8 error regression cases."
  IO.println "Passed M2 v3 failed-draw and unsupported-counter snapshot admission regressions."

end Mtg.Tests.M2
