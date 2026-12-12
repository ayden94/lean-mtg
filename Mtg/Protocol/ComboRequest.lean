import Mtg.Protocol.PlayCodec
import Mtg.Combo.Engine

namespace Mtg.Combo
open Lean

deriving instance FromJson, ToJson for ObjectRef, PlayerRef, Recipient, CounterKind
deriving instance FromJson, ToJson for Destination, PermanentKind, TargetRule
deriving instance FromJson, ToJson for Condition, Effect, Instruction, Cost, Activated
deriving instance FromJson, ToJson for TriggerPattern, Triggered, Replacement, Profile, DeathOrigin, Context
deriving instance FromJson, ToJson for Victim, MoveCause, Event, RuleRef, Origin, Frame
deriving instance FromJson, ToJson for Task, Continuation, Input, Cursor, DamageMark, State
deriving instance FromJson, ToJson for Action, Status, Trace

def errorResponse (code message : String) : Json :=
  Json.mkObj [("version", toJson (4 : Nat)), ("status", toJson "error"),
    ("code", toJson code), ("message", toJson message)]

private def failure (error : Error) : Json :=
  let (code, message) := match error with
    | .invalidState => ("invalid_state", "snapshot violates the v4 scenario invariants")
    | .wrongCursor => ("wrong_cursor", "action not permitted at the current cursor")
    | .wrongPlayer => ("wrong_player", "another player holds the pending input")
    | .invalidChoice => ("invalid_choice", "choice is not one of the pending options")
    | .illegalAbility => ("illegal_ability", "requires a current controlled source and ability index")
    | .illegalCost => ("illegal_cost", "the activation cost cannot be paid as specified")
    | .illegalTarget => ("illegal_target", "target does not meet the ability target rule")
    | .invalidTransition => ("invalid_transition", "transition outside the supported v4 scenario")
    | .primitive reason => ("primitive_failure", s!"zone transition rejected: {reprStr reason}")
  errorResponse code message

private def encode (result : Result) : Json :=
  Json.mkObj [("version", toJson (4 : Nat)), ("status", toJson result.state.cursor.status),
    ("state", toJson result.state),
    ("events", toJson (result.events.map fun event =>
      Json.mkObj [("event", toJson event), ("rules", toJson event.rules)]))]

def handleComboRequest (json : Json) : Except Json Json := do
  let decode : Except String (Except Error Result) := do
    let operation ← json.getObjValAs? String "operation"
    let state ← json.getObjValAs? State "state"
    let fuel ← json.getObjValAs? Nat "fuel"
    match operation with
    | "advance" => return advance state fuel
    | "act" => return act state (← json.getObjValAs? Action "action") fuel
    | _ => throw "unsupported v4 operation"
  let result ← decode.mapError (errorResponse "invalid_request" ·)
  result.map encode |>.mapError failure

end Mtg.Combo
