import Mtg.Play.Catalog

namespace Mtg.Corpus

def revision : String := "oracle-2026-12-11-m6.1"

inductive AbilityImplementation where
  | basicLandMana (mana : Play.ManaKind)
  | unsupported (reason : String)
deriving DecidableEq, Repr

structure Ability where
  id : String
  implementation : AbilityImplementation
deriving DecidableEq, Repr

structure Card where
  oracleId : String
  abilities : List Ability
deriving DecidableEq, Repr

private def basicLand (oracleId : String) (mana : Play.ManaKind) : Card :=
  ⟨oracleId, [⟨"intrinsic-mana", .basicLandMana mana⟩]⟩

def cards : List Card := [
  basicLand "bc71ebf6-2056-41f7-be35-b2e5c34afa99" .white,
  basicLand "b2c6aa39-2d2a-459c-a555-fb48ba993373" .blue,
  basicLand "56719f6a-1a6c-4c0a-8d21-18f7d7350b68" .black,
  basicLand "a3fb7228-e76b-4e96-a40e-20b5fed75685" .red,
  basicLand "b34bb2dc-c1af-4d77-b0b3-a0fb342a5fc6" .green,
  ⟨"cb814e16-acf7-41d5-a357-1323dcc369f3", [
    ⟨"tap-for-mana", .unsupported "v3 cannot activate abilities of creatures"⟩,
    ⟨"counter-to-untap", .unsupported "checked in v4 fixtures, not bound to a complete card profile"⟩]⟩,
  ⟨"79770e65-740a-44c7-bea2-a24e6a722c22", [
    ⟨"reduce-counters", .unsupported "checked in v4 fixtures, not bound to a complete card profile"⟩]⟩]

inductive ResolveError where
  | revisionMismatch
  | unknownIdentity
  | unsupportedCard
deriving DecidableEq, Repr

/-- Resolution is opt-in: a known but partially modeled identity is not a playable profile. -/
def resolve (requestedRevision oracleId : String) : Except ResolveError Play.CatalogEntry := do
  unless requestedRevision == revision do throw .revisionMismatch
  let some card := cards.find? (·.oracleId == oracleId) | throw .unknownIdentity
  match card.abilities with
  | [⟨_, .basicLandMana mana⟩] => return ⟨card.oracleId, .basicLand mana⟩
  | _ => throw .unsupportedCard

end Mtg.Corpus
