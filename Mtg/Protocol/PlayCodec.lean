import Mtg.Protocol.StateCodec
import Mtg.Play.Engine

namespace Mtg.Play
open Lean

deriving instance FromJson, ToJson for Step
deriving instance FromJson, ToJson for Turn
deriving instance FromJson, ToJson for ManaKind
deriving instance FromJson, ToJson for ManaPool
deriving instance FromJson, ToJson for ManaCost
deriving instance FromJson, ToJson for PlayerMana
deriving instance FromJson, ToJson for SpellSpeed
deriving instance FromJson, ToJson for TargetRule
deriving instance FromJson, ToJson for Recipient

instance : FromJson LifeEffect where
  fromJson? json := do
    let kind ← json.getObjValAs? String "kind"
    let amount ← json.getObjValAs? Nat "amount"
    match kind with
    | "gainLife" => return .gainLife amount
    | "loseLife" => return .loseLife amount
    | _ => throw "unsupported life effect"

instance : ToJson LifeEffect where
  toJson effect :=
    let (kind, amount) := match effect with
      | .gainLife amount => ("gainLife", amount)
      | .loseLife amount => ("loseLife", amount)
    Json.mkObj [("kind", toJson kind), ("amount", toJson amount)]

deriving instance FromJson, ToJson for LifeInstruction
deriving instance FromJson, ToJson for LifeSpell

instance : FromJson CardProfile where
  fromJson? json := do
    match ← json.getObjValAs? String "type" with
    | "basicLand" => return .basicLand (← json.getObjValAs? ManaKind "mana")
    | "lifeSpell" => return .lifeSpell (← json.getObjValAs? LifeSpell "spell")
    | _ => throw "unsupported card profile"

instance : ToJson CardProfile where
  toJson profile := match profile with
    | .basicLand mana => Json.mkObj [("type", toJson "basicLand"), ("mana", toJson mana)]
    | .lifeSpell spell => Json.mkObj [("type", toJson "lifeSpell"), ("spell", toJson spell)]

deriving instance FromJson, ToJson for CatalogEntry
deriving instance FromJson, ToJson for StackEntry

instance : FromJson Outcome where
  fromJson? json := do
    match ← json.getObjValAs? String "type" with
    | "winner" => return .winner (← json.getObjValAs? PlayerId "player")
    | "draw" => return .draw
    | _ => throw "unsupported outcome"

instance : ToJson Outcome where
  toJson outcome := match outcome with
    | .winner player => Json.mkObj [("type", toJson "winner"), ("player", toJson player)]
    | .draw => Json.mkObj [("type", toJson "draw")]

private def tagged (kind : String) (fields : List (String × Json) := []) : Json :=
  Json.mkObj (("type", toJson kind) :: fields)

instance : FromJson Cursor where
  fromJson? json := do
    match ← json.getObjValAs? String "type" with
    | "beginStep" => return .beginStep
    | "checkSba" =>
      let player ← json.getObjValAs? PlayerId "player"
      return .checkSba player (← json.getObjValAs? Bool "passed")
    | "priority" =>
      let player ← json.getObjValAs? PlayerId "player"
      return .priority player (← json.getObjValAs? Bool "passed")
    | "resolveTop" => return .resolveTop
    | "chooseCast" =>
      let player ← json.getObjValAs? PlayerId "player"
      let source ← json.getObjValAs? ObjectId "source"
      return .chooseCast player source (← json.getObjValAs? Bool "passed")
    | "chooseDiscard" =>
      let player ← json.getObjValAs? PlayerId "player"
      return .chooseDiscard player (← json.getObjValAs? Nat "count")
    | "finishCleanup" => return .finishCleanup
    | "gameOver" => return .gameOver (← json.getObjValAs? Outcome "outcome")
    | _ => throw "unsupported game cursor"

instance : ToJson Cursor where
  toJson cursor := match cursor with
    | .beginStep => tagged "beginStep"
    | .checkSba player passed => tagged "checkSba" [
        ("player", toJson player), ("passed", toJson passed)]
    | .priority player passed => tagged "priority" [
        ("player", toJson player), ("passed", toJson passed)]
    | .resolveTop => tagged "resolveTop"
    | .chooseCast player source passed => tagged "chooseCast" [
        ("player", toJson player), ("source", toJson source), ("passed", toJson passed)]
    | .chooseDiscard player count => tagged "chooseDiscard" [
        ("player", toJson player), ("count", toJson count)]
    | .finishCleanup => tagged "finishCleanup"
    | .gameOver outcome => tagged "gameOver" [("outcome", toJson outcome)]

deriving instance FromJson, ToJson for PlayState
deriving instance FromJson, ToJson for RunStatus
deriving instance FromJson, ToJson for TraceEvent

instance : FromJson PlayAction where
  fromJson? json := do
    let actor ← json.getObjValAs? PlayerId "player"
    match ← json.getObjValAs? String "type" with
    | "pass" => return .pass actor
    | "playLand" => return .playLand actor (← json.getObjValAs? ObjectId "source")
    | "activateMana" => return .activateMana actor (← json.getObjValAs? ObjectId "source")
    | "requestCast" => return .requestCast actor (← json.getObjValAs? ObjectId "source")
    | "commitCast" =>
      let target ← json.getObjValAs? (Option PlayerId) "target"
      return .commitCast actor target (← json.getObjValAs? ManaPool "payment")
    | "cancelCast" => return .cancelCast actor
    | "discard" => return .discard actor (← json.getObjValAs? (List ObjectId) "cards")
    | _ => throw "unsupported play action"

instance : ToJson PlayAction where
  toJson action := match action with
    | .pass player => tagged "pass" [("player", toJson player)]
    | .playLand player source => tagged "playLand" [("player", toJson player), ("source", toJson source)]
    | .activateMana player source => tagged "activateMana" [
        ("player", toJson player), ("source", toJson source)]
    | .requestCast player source => tagged "requestCast" [
        ("player", toJson player), ("source", toJson source)]
    | .commitCast player target payment => tagged "commitCast" [
        ("player", toJson player), ("target", toJson target), ("payment", toJson payment)]
    | .cancelCast player => tagged "cancelCast" [("player", toJson player)]
    | .discard player cards => tagged "discard" [("player", toJson player), ("cards", toJson cards)]

end Mtg.Play
