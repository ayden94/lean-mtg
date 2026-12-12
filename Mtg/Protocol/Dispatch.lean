import Mtg.Protocol
import Mtg.Protocol.StateRequest
import Mtg.Protocol.PlayRequest
import Mtg.Protocol.ComboRequest
import Mtg.Protocol.LoopRequest
import Mtg.Protocol.MechanicsRequest
import Mtg.Protocol.CorpusRequest

namespace Mtg
open Lean

def handleProtocolRequest (input : String) : Except Json Json := do
  let json ← (Json.parse input).mapError (fun message => (RequestError.invalidJson message).encodeJson)
  match json.getObjValAs? Nat "version" with
  | .ok 7 => Corpus.handleCorpusRequest json
  | .ok 6 => Mechanics.handleMechanicsRequest json
  | .ok 5 => Loop.handleLoopRequest json
  | .ok 4 => Combo.handleComboRequest json
  | .ok 3 => Play.handlePlayRequest json
  | .ok 2 => handleStateRequest json
  | _ =>
    let request ← (Request.fromJson json).mapError
      (fun message => (RequestError.invalidRequest message).encodeJson)
    return request.execute

end Mtg
