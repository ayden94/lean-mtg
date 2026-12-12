import Mtg.Protocol.CorpusRequest
import Std.Data.HashSet

open Lean Mtg.Corpus

private def select (json : Json) : Except String (Option (String × String)) := do
  let language ← json.getObjValAs? String "lang"
  let games ← json.getObjValAs? (List String) "games"
  let legalities ← json.getObjVal? "legalities"
  let legacy ← legalities.getObjValAs? String "legacy"
  if language != "en" || !games.contains "paper" ||
      !["legal", "banned", "restricted"].contains legacy then
    return none
  let id ← json.getObjValAs? String "oracle_id"
  if id.isEmpty then throw "empty oracle_id for an in-scope record"
  return some (id, legacy)

def main : IO Unit := do
  let input ← IO.getStdin
  let mut row := 0
  let mut seen : Std.HashSet String := {}
  let mut covered : Std.HashSet String := {}
  let mut output : Array Json := #[]
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    row := row + 1
    let result := (Json.parse line).bind select
    let selection ← match result with
      | .ok value => pure value
      | .error message => throw (IO.userError s!"Oracle row {row}: {message}")
    if let some (id, legacy) := selection then
      if seen.contains id then throw (IO.userError s!"Duplicate in-scope Oracle identity: {id}")
      seen := seen.insert id
      let entry := cards.find? (·.oracleId == id)
      if entry.isSome then covered := covered.insert id
      let coverage := match resolve revision id with
        | .ok _ => "executable_profile"
        | .error .unsupportedCard => "unsupported_profile"
        | .error .unknownIdentity => "unclassified_abilities"
        | .error .revisionMismatch => "revision_mismatch"
      output := output.push (Json.mkObj [
        ("oracleId", toJson id), ("legacy", toJson legacy), ("coverage", toJson coverage),
        ("abilities", toJson (entry.map (·.abilities)))])
  if row != 39412 || seen.size != 31543 || covered.size != cards.length then
    throw (IO.userError s!"Unexpected inventory: {row} input rows, {seen.size} in-scope IDs, {covered.size} registered entries")
  IO.println (Json.mkObj [("revision", toJson revision), ("sourceRows", toJson row),
    ("inScope", toJson seen.size), ("cards", toJson output)]).compress
