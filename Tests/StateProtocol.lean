import Tests.Model

namespace Mtg.Tests
open Lean

private def decode (label : String) (result : Except String α) : IO α :=
  match result with
  | .ok parsed => pure parsed
  | .error reason => throw (IO.userError s!"{label}: {reason}")

private def runStateCli (input : String) : IO (UInt32 × Json) := do
  let result ← IO.Process.output { cmd := ".lake/build/bin/mtg" } (some input)
  let response ← decode "CLI JSON" (Json.parse result.stdout)
  return (result.exitCode, response)

private def success (input : String) : IO Json := do
  let (exitCode, response) ← runStateCli input
  let status ← decode "status" (response.getObjValAs? String "status")
  let version ← decode "version" (response.getObjValAs? Nat "version")
  assertTrue s!"Expected v2 success, got {response.compress}"
    (exitCode == 0 && status == "success" && version == 2)
  return response

private def stateRequest (operation : String) (state : GameState) (field : String × Json) : Json :=
  Json.mkObj [("version", toJson (2 : Nat)), ("operation", toJson operation),
    ("state", toJson state), field]

private def responseState (response : Json) : IO GameState :=
  decode "state" (response.getObjValAs? GameState "state")

private def responseEvents (response : Json) : IO (List GameEvent) :=
  decode "events" (response.getObjValAs? (List GameEvent) "events")

private def testExample : IO Unit := do
  let input ← IO.FS.readFile "examples/move-card.json"

  let response ← success input

  let state ← responseState response
  let events ← responseEvents response
  let expected := { heldCreature with
    id := ⟨8⟩
    zone := .graveyard .p2
    controller := none
    counters := [] }
  assertTrue "v2 example: wire move -> fresh object, original physical card and cleared counters"
    (decide (state = ⟨⟨20, 19⟩, 9, [expected]⟩))
  assertTrue "v2 example: wire move -> event contains old/new identifiers"
    (decide (events = [.moved ⟨⟨4⟩, ⟨8⟩, ⟨104⟩, .battlefield, .graveyard .p2⟩]))

private def testSnapshotAndReplay : IO Unit := do
  let request := stateRequest "replay" fixtureState ("actions", json% [])

  let snapshot ← success request.compress
  let decoded ← responseState snapshot
  let initialEvents ← responseEvents snapshot

  assertTrue "v2 snapshot: empty replay -> typed state round trip and no events"
    (decide (decoded = fixtureState ∧ initialEvents = []))
  let shuffle := json% {"type": "shuffle", "player": "p1", "order": [2, 1]}
  let move := json% {"type": "move", "source": 4, "destination": {"type": "graveyard", "player": "p2"},
    "placement": "top", "controller": null}
  let first ← success (stateRequest "step" decoded ("action", shuffle)).compress
  let midState ← responseState first
  let second ← success (stateRequest "step" midState ("action", move)).compress
  let finalState ← responseState second
  let all ← success (stateRequest "replay" fixtureState
    ("actions", Json.arr #[shuffle, move])).compress
  let replayState ← responseState all
  let replayEvents ← responseEvents all
  let firstEvents ← responseEvents first
  let secondEvents ← responseEvents second
  assertTrue "v2 replay: two independent step requests -> same state and chronological events"
    (decide (finalState = replayState ∧ replayEvents = firstEvents ++ secondEvents))

private def testWireView : IO Unit := do
  let response ← success (stateRequest "view" fixtureState ("viewer", toJson "p1")).compress
  let rawView ← decode "view" (response.getObjVal? "view")
  let view ← decode "typed view" (fromJson? (α := PlayerView) rawView)
  let visible ← decode "visible objects" (rawView.getObjValAs? (List Json) "visibleObjects")

  assertTrue "v2 view: opponent hand and both libraries not encoded"
    (decide (view.visibleObjects.map (fun object => object.id.value) = [4, 5]))
  assertTrue "v2 view: visible objects do not encode physical IDs"
    (visible.all fun object =>
      match object.getObjVal? "card", object.getObjVal? "cardId" with
      | .error _, .error _ => true
      | _, _ => false)

private def assertStateError (label : String) (request : Json)
    (expected : String × Option Nat) : IO Unit := do
  let (exitCode, response) ← runStateCli request.compress
  let status ← decode "error status" (response.getObjValAs? String "status")
  let code ← decode "error code" (response.getObjValAs? String "code")
  let version ← decode "error version" (response.getObjValAs? Nat "version")
  let indexMatches := match expected.2, response.getObjValAs? Nat "actionIndex" with
    | none, .error _ => true
    | some index, .ok actual => index == actual
    | _, _ => false
  assertTrue s!"{label}: expected {expected.1}, got {response.compress}"
    (exitCode == 1 && version == 2 && status == "error" && code == expected.1 && indexMatches)

private def testWireErrors : IO Unit := do
  let wrongOwner := json% {"type": "move", "source": 4, "destination": {"type": "hand", "player": "p1"},
    "placement": "top", "controller": null}
  let stale := json% {"type": "move", "source": 99, "destination": {"type": "graveyard", "player": "p2"},
    "placement": "top", "controller": null}
  let negative := json% {"type": "move", "source": -1, "destination": {"type": "exile"},
    "placement": "top", "controller": null}
  let invalid := { fixtureState with nextObjectId := 1 }
  let cases := [
    ("invalid state", stateRequest "step" invalid ("action", toJson (GameAction.move toOwnerGraveyard)),
      "invalid_state"),
    ("invalid state view", stateRequest "view" invalid ("viewer", toJson "p1"), "invalid_state"),
    ("wrong owner", stateRequest "step" fixtureState ("action", wrongOwner), "invalid_move"),
    ("stale ID", stateRequest "step" fixtureState ("action", stale), "object_not_found"),
    ("negative ID", stateRequest "step" fixtureState ("action", negative), "invalid_request"),
    ("missing shuffle card", stateRequest "step" fixtureState
      ("action", json% {"type": "shuffle", "player": "p1", "order": [1]}), "invalid_shuffle"),
    ("unsupported operation", stateRequest "cast" fixtureState ("action", Json.null), "invalid_request"),
    ("unsupported action", stateRequest "step" fixtureState
      ("action", json% {"type": "cast"}), "invalid_request"),
    ("missing state", json% {"version": 2, "operation": "view", "viewer": "p1"}, "invalid_request")]
  for (label, request, code) in cases do
    assertStateError s!"v2: {label}" request (code, none)
  assertStateError "v2: invalid snapshot with empty replay"
    (stateRequest "replay" invalid ("actions", json% [])) ("invalid_state", some 0)
  let repeated := toJson (GameAction.move toOwnerGraveyard)
  assertStateError "v2: stale ID at second action"
    (stateRequest "replay" fixtureState ("actions", Json.arr #[repeated, repeated]))
    ("object_not_found", some 1)

def runStateProtocolTests : IO Unit := do
  testExample
  testSnapshotAndReplay
  testWireView
  testWireErrors
  IO.println "Passed M1 v2 CLI example, snapshot/replay/view and 11 error regression cases."

end Mtg.Tests
