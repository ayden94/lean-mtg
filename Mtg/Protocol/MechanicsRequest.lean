import Mtg.Protocol.PlayCodec
import Mtg.Mechanics.Scenario

namespace Mtg.Mechanics
open Lean

instance : FromJson Seat where
  fromJson? json := Seat.mk <$> json.getNat?

instance : ToJson Seat where
  toJson seat := toJson seat.index

deriving instance FromJson, ToJson for CombatKeyword, CombatPlayer, PermanentStatus
deriving instance FromJson, ToJson for TokenSpec, RuleText, Evaluated, Selector, Modification
deriving instance FromJson, ToJson for ContinuousEffect, Battlefield
deriving instance FromJson, ToJson for CostOption, CastingCosts, CostSelection, CombatSpellEffect
deriving instance FromJson, ToJson for CombatSpell, SeatPool
deriving instance FromJson, ToJson for Face, FaceLayout, FaceDefinition, FaceOrientation, FaceZone
deriving instance FromJson, ToJson for FacedObject, FacedPermanent
deriving instance FromJson, ToJson for Attack, Block, CombatVictim, CombatDamage, ScenarioAction
deriving instance ToJson for Seating, Priority, MatchOutcome, StrikeStep, Engagement, CombatCursor
deriving instance ToJson for Combat, CombatEvent, TokenTrigger, BattleTrace, Battle, ScenarioFrame
deriving instance ToJson for ScenarioCursor

instance : ToJson Scenario where
  toJson scenario := Json.mkObj [
    ("seating", toJson scenario.seating), ("battle", toJson scenario.battle),
    ("cursor", toJson scenario.cursor), ("stack", toJson scenario.stack),
    ("mana", toJson scenario.mana), ("graveyard", toJson scenario.graveyard),
    ("handCounts", toJson (scenario.seating.present.map fun seat =>
      (seat, (scenario.hands.filter (·.owner == seat)).length)))]

private def errorResponse (code message : String) : Json :=
  Json.mkObj [("version", toJson (6 : Nat)), ("status", toJson "error"),
    ("code", toJson code), ("message", toJson message)]

private def BattleTrace.rules : BattleTrace → List String
  | .combat (.tapAttackers _) => ["508.1f"]
  | .combat (.dealDamage _) => ["510.1", "510.2"]
  | .died _ => ["704.3", "704.5f", "704.5g", "704.5h"]
  | .lost _ => ["104.3a", "704.5a", "800.4a"]
  | .queued _ => ["603.2", "603.6c", "603.10a"]
  | .createdToken .. => ["111.2", "608.2c", "701.7"]
  | .spellCast .. => ["118.9", "601.2"]
  | .spellResolved .. => ["608.2b", "608.2c", "608.2n"]
  | .turnedUp _ => ["116", "708.7", "708.8"]
  | .transformed _ => ["701.27", "712.15"]

private def optionalList [FromJson α] (json : Json) (key : String) : Except String (List α) :=
  match json.getObjVal? key with
  | .ok data => fromJson? data
  | .error _ => .ok []

def handleMechanicsRequest (json : Json) : Except Json Json := do
  let decode : Except String
      (List CombatPlayer × Seat × Battlefield × Nat × List CombatSpell × List SeatPool ×
        List FacedPermanent × List ScenarioAction) := do
    let operation ← json.getObjValAs? String "operation"
    unless operation == "replayCombat" do throw "unsupported v6 operation"
    return (← json.getObjValAs? _ "players", ← json.getObjValAs? _ "active",
      ← json.getObjValAs? _ "field", ← json.getObjValAs? _ "nextObjectId",
      ← optionalList json "hands", ← optionalList json "mana",
      ← optionalList json "faces",
      ← json.getObjValAs? _ "actions")
  let (players, active, field, nextObjectId, hands, mana, faces, actions) ←
    decode.mapError (errorResponse "invalid_request")
  if players.length > 8 || field.effects.length > 32 || field.printed.length + faces.length > 256 ||
      actions.length > 512 || hands.length > 64 || mana.length > 8 then
    throw (errorResponse "request_limit" "v6 combat replay exceeds its scenario limits")
  let start ← (Scenario.start players active field nextObjectId hands mana faces).mapError fun error =>
    errorResponse "invalid_state" (reprStr error)
  let (final, reversedEvents) ← actions.foldlM (fun (current, events) action => do
    let (changed, stepEvents) ← (current.act action).mapError fun error =>
      errorResponse "illegal_action" (reprStr error)
    return (changed, stepEvents.reverse ++ events)) (start, [])
  let events := reversedEvents.reverse.map fun event =>
    Json.mkObj [("event", toJson event), ("rules", toJson event.rules)]
  return Json.mkObj [("version", toJson (6 : Nat)), ("status", toJson "scenario"),
    ("state", toJson final), ("events", toJson events)]

end Mtg.Mechanics
