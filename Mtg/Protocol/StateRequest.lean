import Mtg.Protocol.StateCodec

namespace Mtg
open Lean

inductive StateRequest where
  | step (state : GameState) (action : GameAction)
  | replay (state : GameState) (actions : List GameAction)
  | view (state : GameState) (viewer : PlayerId)

def StateRequest.fromJson (json : Json) : Except String StateRequest := do
  let operation ← json.getObjValAs? String "operation"
  let state ← json.getObjValAs? GameState "state"
  match operation with
  | "step" => return .step state (← json.getObjValAs? GameAction "action")
  | "replay" => return .replay state (← json.getObjValAs? (List GameAction) "actions")
  | "view" => return .view state (← json.getObjValAs? PlayerId "viewer")
  | _ => throw "unsupported operation"

private def errorResponse (code message : String) (actionIndex : Option Nat := none) : Json :=
  let fields := [
    ("version", toJson (2 : Nat)), ("status", toJson "error"),
    ("code", toJson code), ("message", toJson message)]
  Json.mkObj (match actionIndex with
    | none => fields
    | some index => ("actionIndex", toJson index) :: fields)

private def transitionErrorResponse (reason : TransitionError)
    (actionIndex : Option Nat := none) : Json :=
  let (code, message) := match reason with
    | .invalidState => ("invalid_state", "snapshot violates structural state invariants")
    | .objectNotFound => ("object_not_found", "object ID is not present in the current state")
    | .invalidMove => ("invalid_move", "unsupported destination, placement or controller")
    | .invalidShuffle => ("invalid_shuffle", "order must contain exactly the target library objects")
  errorResponse code message actionIndex

private def stateResponse (state : GameState) (events : List GameEvent) : Json :=
  Json.mkObj [
    ("version", toJson (2 : Nat)), ("status", toJson "success"),
    ("state", toJson state), ("events", toJson events)]

def StateRequest.execute : StateRequest → Except Json Json
  | .step state action => do
    let result ← (Mtg.step state action).mapError fun reason => transitionErrorResponse reason
    return stateResponse result.after [result.event]
  | .replay state actions => do
    let result ← (Mtg.replay state actions).mapError fun failure =>
      transitionErrorResponse failure.reason (some failure.actionIndex)
    return stateResponse result.state result.events
  | .view state viewer =>
    if state.WellFormed then
      .ok (Json.mkObj [("version", toJson (2 : Nat)), ("status", toJson "success"),
        ("view", toJson (state.viewFor viewer))])
    else .error (transitionErrorResponse .invalidState)

def handleStateRequest (json : Json) : Except Json Json := do
  let request ← (StateRequest.fromJson json).mapError (errorResponse "invalid_request" ·)
  request.execute

end Mtg
