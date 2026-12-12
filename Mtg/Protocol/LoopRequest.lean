import Mtg.Protocol.ComboRequest
import Mtg.Loop.Shortcut

namespace Mtg.Loop
open Lean

deriving instance FromJson, ToJson for TransitionError, Combo.Error, Stop
deriving instance FromJson, ToJson for Decision, Growth, Recurrence, Budget
deriving instance FromJson, ToJson for Classification, Analysis, Proposal, Response, Shortcut

private def response (status : String) (fields : List (String × Json) := []) : Json :=
  Json.mkObj (("version", toJson (5 : Nat)) :: ("status", toJson status) :: fields)

private def invRequest (message : String) : Json :=
  response "error" [("code", toJson "invalid_request"), ("message", toJson message)]

private def failure (stop : Stop) : Except Json Json :=
  let reason := [("reason", toJson stop)]
  match stop with
  | .automaticBudget | .actionBudget => .ok (response "suspended" reason)
  | .pendingChoice | .notShortcuttable => .ok (response "notShortcuttable" reason)
  | .noInvariant => .ok (response "unknown" reason)
  | _ =>
    .error (response "error" (("code", toJson "shortcut_rejected") :: reason))

private def encodeShortcut : Shortcut → Json
  | .taken state rounds =>
    response "taken" [("state", toJson state), ("rounds", toJson rounds),
      ("rules", toJson (["733.2a", "733.2b", "733.2c"] : List String))]
  | .intervene state decision rounds index =>
    response "interventionRequired" [("state", toJson state), ("decision", toJson decision),
      ("completedRounds", toJson rounds), ("actionIndex", toJson index),
      ("rules", toJson (["733.2b", "733.2c"] : List String))]
  | .mandatoryDraw =>
    response "gameOver" [("outcome", toJson Mtg.Play.Outcome.draw),
      ("rules", toJson (["104.4b", "733.4", "733.5"] : List String))]

private def encodeIntervention (result : Combo.Result) : Json :=
  response "intervened" [("state", toJson result.state), ("scenarioStatus", toJson result.state.cursor.status),
    ("events", toJson (result.events.map fun event =>
      Json.mkObj [("event", toJson event), ("rules", toJson event.rules)])),
    ("rules", toJson (["733.2c"] : List String))]

def handleLoopRequest (json : Json) : Except Json Json := do
  let parsed : Except String (Except Json Json) := do
    let operation ← json.getObjValAs? String "operation"
    let state ← json.getObjValAs? Combo.State "state"
    let budget ← json.getObjValAs? Budget "budget"
    match operation with
    | "analyze" =>
      let actions ← json.getObjValAs? (List Combo.Action) "actions"
      let bounded ← match json.getObjVal? "bounded" with
        | .error _ => pure none
        | .ok value => fromJson? (α := Option Nat) value
      let analysis := analyze state actions budget bounded
      return .ok (response "analysis" [("analysis", toJson analysis)])
    | "shortcut" | "intervene" =>
      let proposal ← json.getObjValAs? Proposal "proposal"
      let answer ← json.getObjValAs? Response "response"
      if operation = "shortcut" then
        return match takeShortcut state proposal answer budget with
          | .ok shortcut => .ok (encodeShortcut shortcut)
          | .error stop => failure stop
      else
        let action ← json.getObjValAs? Combo.Action "action"
        return match performIntervention state proposal answer action budget with
          | .ok result => .ok (encodeIntervention result)
          | .error stop => failure stop
    | _ => throw "unsupported v5 operation"
  let result ← parsed.mapError invRequest
  result

end Mtg.Loop
