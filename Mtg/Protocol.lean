import Lean.Data.Json
import Mtg.Life

namespace Mtg

open Lean

structure Request where
  state : LifeState
  card : CardDefinition
  target : PlayerId

inductive RequestError where
  | invalidJson (message : String)
  | invalidRequest (message : String)
deriving Repr

def RequestError.encodeJson (requestError : RequestError) : Json :=
  let (code, message) := match requestError with
    | .invalidJson message => ("invalid_json", message)
    | .invalidRequest message => ("invalid_request", message)
  Json.mkObj [
    ("version", toJson (1 : Nat)), ("status", toJson "error"),
    ("code", toJson code), ("message", toJson message)]

private def parseTarget : String → Except String PlayerId
  | "p1" => .ok .p1
  | "p2" => .ok .p2
  | _ => .error "target must be p1 or p2"

private def parseEffect (effect : Json) : Except String LifeEffect := do
  let kind ← (← effect.getObjVal? "kind").getStr?
  let amount ← (← effect.getObjVal? "amount").getNat?
  match kind with
  | "gainLife" => return .gainLife amount
  | "loseLife" => return .loseLife amount
  | _ => throw "unsupported effect kind"

def Request.fromJson (json : Json) : Except String Request := do
  let version ← (← json.getObjVal? "version").getNat?
  if version != 1 then
    throw "unsupported protocol version"
  let state ← json.getObjVal? "state"
  let playerOneLife ← (← state.getObjVal? "playerOneLife").getInt?
  let playerTwoLife ← (← state.getObjVal? "playerTwoLife").getInt?
  let card ← json.getObjVal? "card"
  let cardId ← (← card.getObjVal? "id").getStr?
  if cardId.isEmpty then
    throw "card id must not be empty"
  let effect ← parseEffect (← card.getObjVal? "effect")
  let target ← parseTarget (← (← json.getObjVal? "target").getStr?)
  return {
    state := ⟨playerOneLife, playerTwoLife⟩,
    card := ⟨cardId, effect⟩,
    target := target
  }

private def encodeState (state : LifeState) : Json :=
  Json.mkObj [
    ("playerOneLife", toJson state.playerOneLife),
    ("playerTwoLife", toJson state.playerTwoLife)]

def Request.execute (request : Request) : Json :=
  let nextState := applyLifeEffect request.state request.target request.card.effect
  let target := match request.target with
    | .p1 => "p1"
    | .p2 => "p2"
  let (kind, amount) := match request.card.effect with
    | .gainLife amount => ("gainLife", amount)
    | .loseLife amount => ("loseLife", amount)
  Json.mkObj [
    ("version", toJson (1 : Nat)), ("status", toJson "success"),
    ("state", encodeState nextState),
    ("event", Json.mkObj [
      ("kind", toJson kind), ("cardId", toJson request.card.id),
      ("target", toJson target), ("amount", toJson amount)])]

def handleRequest (input : String) : Except RequestError Json := do
  let json ← (Json.parse input).mapError RequestError.invalidJson
  let request ← (Request.fromJson json).mapError RequestError.invalidRequest
  return request.execute

end Mtg
