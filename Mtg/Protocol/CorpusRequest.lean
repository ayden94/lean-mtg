import Mtg.Corpus
import Mtg.Protocol.PlayCodec

namespace Mtg.Corpus
open Lean

deriving instance ToJson for AbilityImplementation, Ability, Card

private def errorResponse (code : String) : Json :=
  Json.mkObj [("version", toJson (7 : Nat)), ("status", toJson "error"),
    ("revision", toJson revision), ("code", toJson code)]

def handleCorpusRequest (json : Json) : Except Json Json := do
  let requestedRevision ← (json.getObjValAs? String "revision").mapError
    (fun _ => errorResponse "invalid_request")
  unless requestedRevision == revision do throw (errorResponse "revision_mismatch")
  let operation ← (json.getObjValAs? String "operation").mapError
    (fun _ => errorResponse "invalid_request")
  let fields ← match operation with
    | "coverage" => pure [("cards", toJson cards)]
    | "resolveCard" => do
      let oracleId ← (json.getObjValAs? String "oracleId").mapError
        (fun _ => errorResponse "invalid_request")
      let profile ← (resolve requestedRevision oracleId).mapError fun error =>
        errorResponse (match error with
          | .revisionMismatch => "revision_mismatch"
          | .unknownIdentity => "unknown_identity"
          | .unsupportedCard => "unsupported_card")
      pure [("entry", toJson profile)]
    | _ => throw (errorResponse "invalid_request")
  return Json.mkObj ([("version", toJson (7 : Nat)), ("status", toJson operation),
    ("revision", toJson revision)] ++ fields)

end Mtg.Corpus
