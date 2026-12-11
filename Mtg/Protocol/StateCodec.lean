import Lean.Data.Json
import Mtg.Rules.Step
import Mtg.Model.Visibility

namespace Mtg
open Lean

instance : FromJson CardId where
  fromJson? json := CardId.mk <$> json.getNat?

instance : ToJson CardId where
  toJson id := toJson id.value

instance : FromJson ObjectId where
  fromJson? json := ObjectId.mk <$> json.getNat?

instance : ToJson ObjectId where
  toJson id := toJson id.value

deriving instance FromJson, ToJson for PlayerId
deriving instance FromJson, ToJson for Color
deriving instance FromJson, ToJson for Placement

instance : FromJson Zone where
  fromJson? json := do
    let kind ← json.getObjValAs? String "type"
    match kind with
    | "library" => return .library (← json.getObjValAs? PlayerId "player")
    | "hand" => return .hand (← json.getObjValAs? PlayerId "player")
    | "graveyard" => return .graveyard (← json.getObjValAs? PlayerId "player")
    | "battlefield" => return .battlefield
    | "stack" => return .stack
    | "exile" => return .exile
    | "command" => return .command
    | _ => throw "unsupported zone"

instance : ToJson Zone where
  toJson zone := match zone with
    | .library player => Json.mkObj [("type", toJson "library"), ("player", toJson player)]
    | .hand player => Json.mkObj [("type", toJson "hand"), ("player", toJson player)]
    | .graveyard player => Json.mkObj [("type", toJson "graveyard"), ("player", toJson player)]
    | .battlefield => Json.mkObj [("type", toJson "battlefield")]
    | .stack => Json.mkObj [("type", toJson "stack")]
    | .exile => Json.mkObj [("type", toJson "exile")]
    | .command => Json.mkObj [("type", toJson "command")]

deriving instance FromJson, ToJson for LifeState
deriving instance FromJson, ToJson for Characteristics
deriving instance FromJson, ToJson for PhysicalCard
deriving instance FromJson, ToJson for Counter
deriving instance FromJson, ToJson for GameObject
deriving instance FromJson, ToJson for GameState
deriving instance FromJson, ToJson for VisibleObject
deriving instance FromJson, ToJson for PlayerView
deriving instance FromJson, ToJson for MoveAction
deriving instance FromJson, ToJson for ShuffleAction
deriving instance FromJson, ToJson for MoveEvent
deriving instance FromJson, ToJson for ShuffleEvent

instance : FromJson GameAction where
  fromJson? json := do
    let kind ← json.getObjValAs? String "type"
    match kind with
    | "move" => return .move (← fromJson? json)
    | "shuffle" => return .shuffle (← fromJson? json)
    | _ => throw "unsupported action"

instance : ToJson GameAction where
  toJson action := match action with
    | .move move => Json.mkObj [
        ("type", toJson "move"), ("source", toJson move.source),
        ("destination", toJson move.destination), ("placement", toJson move.placement),
        ("controller", toJson move.controller)]
    | .shuffle shuffle => Json.mkObj [
        ("type", toJson "shuffle"), ("player", toJson shuffle.player),
        ("order", toJson shuffle.order)]

instance : ToJson GameEvent where
  toJson event := match event with
    | .moved move => Json.mkObj [
        ("type", toJson "moved"), ("oldId", toJson move.oldId),
        ("newId", toJson move.newId), ("cardId", toJson move.cardId),
        ("fromZone", toJson move.fromZone), ("toZone", toJson move.toZone)]
    | .shuffled shuffle => Json.mkObj [
        ("type", toJson "shuffled"), ("player", toJson shuffle.player),
        ("order", toJson shuffle.order)]

instance : FromJson GameEvent where
  fromJson? json := do
    let kind ← json.getObjValAs? String "type"
    match kind with
    | "moved" => return .moved (← fromJson? json)
    | "shuffled" => return .shuffled (← fromJson? json)
    | _ => throw "unsupported event"

end Mtg
