import Mtg
import Tests.StateProtocol
import Tests.PlayProtocol
import Tests.Combo
import Tests.Loop
import Tests.Combat
import Tests.Layers
import Tests.Faces
import Tests.MechanicInputs

open Lean Mtg

private theorem applyLifeEffect_gainLifeP1_addsLife :
    applyLifeEffect ⟨5, 12⟩ .p1 (.gainLife 4) = ⟨9, 12⟩ := by decide

private theorem applyLifeEffect_loseLifeP2_allowsNegativeLife :
    applyLifeEffect ⟨15, 2⟩ .p2 (.loseLife 3) = ⟨15, -1⟩ := by decide

private theorem applyLifeEffect_gainZero_preservesState :
    applyLifeEffect ⟨-3, 7⟩ .p2 (.gainLife 0) = ⟨-3, 7⟩ := by decide

private def fixture (target kind : String) (amount : Json) : Json :=
  Json.mkObj [
    ("version", toJson (1 : Nat)),
    ("state", json% {"playerOneLife": 20, "playerTwoLife": 20}),
    ("card", Json.mkObj [
      ("id", toJson "demo-effect"), ("effect", Json.mkObj [
        ("kind", toJson kind), ("amount", amount)])]),
    ("target", toJson target)]

private def runCli (input : String) : IO (UInt32 × Json) := do
  let result ← IO.Process.output { cmd := ".lake/build/bin/mtg" } (some input)
  match Json.parse result.stdout with
  | .ok response => return (result.exitCode, response)
  | .error message => throw (IO.userError s!"CLI did not emit JSON: {message}\n{result.stdout}")

private def assertSuccess (name : String) (request expected : Json) : IO Unit := do
  let (exitCode, response) ← runCli request.compress

  unless exitCode == 0 && response == expected do
    throw (IO.userError s!"{name}: unexpected exit {exitCode}, response {response.compress}")

private def assertError (name input expectedCode : String) : IO Unit := do
  let (exitCode, response) ← runCli input

  let matchesError := match response.getObjValAs? String "status",
      response.getObjValAs? String "code" with
    | .ok status, .ok code => status == "error" && code == expectedCode
    | _, _ => false
  unless exitCode == 1 && matchesError do
    throw (IO.userError s!"{name}: expected {expectedCode}, got exit {exitCode}, {response.compress}")

def main : IO Unit := do
  assertSuccess "CLI: lose life targeting p2 -> only p2 loses life"
    (fixture "p2" "loseLife" (toJson (3 : Nat)))
    (json% {"version": 1, "status": "success",
      "state": {"playerOneLife": 20, "playerTwoLife": 17},
      "event": {"kind": "loseLife", "cardId": "demo-effect", "target": "p2", "amount": 3}})
  assertSuccess "CLI: gain life targeting p1 -> only p1 gains life"
    (fixture "p1" "gainLife" (toJson (7 : Nat)))
    (json% {"version": 1, "status": "success",
      "state": {"playerOneLife": 27, "playerTwoLife": 20},
      "event": {"kind": "gainLife", "cardId": "demo-effect", "target": "p1", "amount": 7}})
  assertError "CLI: malformed JSON -> invalid_json" "{" "invalid_json"
  let invalidRequests := [
    ("unknown player", fixture "p3" "gainLife" (toJson (1 : Nat))),
    ("unsupported effect", fixture "p1" "drawCard" (toJson (1 : Nat))),
    ("negative amount", fixture "p1" "gainLife" (toJson (-1 : Int))),
    ("string amount", fixture "p1" "gainLife" (toJson "1")),
    ("null amount", fixture "p1" "gainLife" Json.null),
    ("missing target", json% {"version": 1, "state": {"playerOneLife": 20, "playerTwoLife": 20},
      "card": {"id": "demo-effect", "effect": {"kind": "gainLife", "amount": 1}}}),
    ("unsupported version", json% {"version": 99, "state": {"playerOneLife": 20, "playerTwoLife": 20},
      "card": {"id": "demo-effect", "effect": {"kind": "gainLife", "amount": 1}}, "target": "p1"}),
    ("empty card id", json% {"version": 1, "state": {"playerOneLife": 20, "playerTwoLife": 20},
      "card": {"id": "", "effect": {"kind": "gainLife", "amount": 1}}, "target": "p1"})]
  for (scenario, request) in invalidRequests do
    assertError s!"CLI: {scenario} -> invalid_request" request.compress "invalid_request"
  IO.println "Passed 3 compile-time state transition checks and 11 CLI regression cases."
  Mtg.Tests.runModelTests
  Mtg.Tests.runStateProtocolTests
  Mtg.Tests.M2.runPlayTests
  Mtg.Tests.M3.runComboTests
  Mtg.Tests.M4.runLoopTests
  Mtg.Tests.M5.runCombatTests
  Mtg.Tests.M5.runLayerTests
  Mtg.Tests.M5.runFaceTests
  Mtg.Tests.M5.runMechanicInputTests
  let forest := "b34bb2dc-c1af-4d77-b0b3-a0fb342a5fc6"
  let resolveCard (revision oracleId : String) := Json.mkObj [
    ("version", toJson (7 : Nat)), ("revision", toJson revision),
    ("operation", toJson "resolveCard"), ("oracleId", toJson oracleId)]
  let corpusRevision := "oracle-2026-12-11-m6.1"
  assertSuccess "CLI v7: Forest resolves to its executable green mana profile"
    (resolveCard corpusRevision forest)
    (json% {"version": 7, "status": "resolveCard", "revision": "oracle-2026-12-11-m6.1",
      "entry": {"definitionId": "b34bb2dc-c1af-4d77-b0b3-a0fb342a5fc6",
        "profile": {"type": "basicLand", "mana": "green"}}})
  assertError "CLI v7: existing identity with stale revision cannot resolve"
    (resolveCard "stale" forest).compress "revision_mismatch"
  assertError "CLI v7: known partial creature cannot resolve as playable"
    (resolveCard corpusRevision "cb814e16-acf7-41d5-a357-1323dcc369f3").compress "unsupported_card"
  assertError "CLI v7: unregistered identity cannot resolve as a no-op"
    (resolveCard corpusRevision "00000000-0000-0000-0000-000000000000").compress "unknown_identity"
