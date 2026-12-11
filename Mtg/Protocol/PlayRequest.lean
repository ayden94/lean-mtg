import Mtg.Protocol.PlayCodec

namespace Mtg.Play
open Lean

inductive PlayRequest where
  | advance (state : PlayState) (fuel : Nat)
  | act (state : PlayState) (action : PlayAction) (fuel : Nat)

def PlayRequest.fromJson (json : Json) : Except String PlayRequest := do
  let operation ← json.getObjValAs? String "operation"
  let state ← json.getObjValAs? PlayState "state"
  let fuel ← json.getObjValAs? Nat "fuel"
  match operation with
  | "advance" => return .advance state fuel
  | "act" => return .act state (← json.getObjValAs? PlayAction "action") fuel
  | _ => throw "unsupported play operation"

private def playErrorResponse (code message : String) : Json :=
  Json.mkObj [("version", toJson (3 : Nat)), ("status", toJson "error"),
    ("code", toJson code), ("message", toJson message)]

private def playFailure (error : PlayError) : Json :=
  let (code, message) := match error with
    | .invalidState => ("invalid_state", "snapshot violates M2 play-state invariants")
    | .wrongCursor => ("wrong_cursor", "action is not permitted at this input or automatic cursor")
    | .wrongPlayer => ("wrong_player", "another player holds priority or the pending choice")
    | .objectNotFound => ("object_not_found", "source object is not present in the current snapshot")
    | .illegalLand => ("illegal_land", "land play violates timing, zone, type or land count")
    | .illegalMana => ("illegal_mana", "mana action requires an untapped controlled basic land")
    | .illegalCast => ("illegal_cast", "spell source or timing is not legal in M2")
    | .illegalTarget => ("illegal_target", "target does not satisfy the spell's target rule")
    | .illegalPayment => ("illegal_payment", "payment must be exactly the cost and available in the pool")
    | .invalidDiscard => ("invalid_discard", "discard selection must contain exactly the required current hand IDs")
    | .primitiveFailure reason => ("primitive_failure", s!"M1 zone transition rejected: {reprStr reason}")
    | .invalidTransition => ("invalid_transition", "internal candidate violated M2 state invariants")
  playErrorResponse code message

private def encodeResult (result : RunResult) : Json :=
  Json.mkObj [
    ("version", toJson (3 : Nat)), ("status", toJson result.status),
    ("state", toJson result.state),
    ("events", Json.arr (result.events.map (fun event =>
      Json.mkObj [("event", toJson event), ("rules", toJson event.rules)])).toArray)]

def PlayRequest.execute : PlayRequest → Except Json Json
  | .advance state fuel => (Mtg.Play.advance state fuel).map encodeResult |>.mapError playFailure
  | .act state action fuel => (Mtg.Play.perform state action fuel).map encodeResult |>.mapError playFailure

def handlePlayRequest (json : Json) : Except Json Json := do
  let request ← (PlayRequest.fromJson json).mapError (playErrorResponse "invalid_request" ·)
  request.execute

end Mtg.Play
