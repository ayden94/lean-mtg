import Mtg.Play.Mana
import Mtg.Model.State

namespace Mtg.Play

inductive SpellSpeed where
  | instant | sorcery
deriving DecidableEq, Repr

inductive TargetRule where
  | none | player | opponent
deriving DecidableEq, Repr

def TargetRule.accepts (rule : TargetRule) (controller : PlayerId)
    (target : Option PlayerId) : Bool :=
  match rule, target with
  | .none, Option.none => true
  | .player, Option.some _ => true
  | .opponent, Option.some targetPlayer => decide (targetPlayer ≠ controller)
  | _, _ => false

inductive Recipient where
  | controller | target
deriving DecidableEq, Repr

structure LifeInstruction where
  recipient : Recipient
  effect : LifeEffect
deriving DecidableEq, Repr

structure LifeSpell where
  speed : SpellSpeed
  cost : ManaCost
  target : TargetRule
  instructions : List LifeInstruction
deriving DecidableEq, Repr

def LifeSpell.isSupported (spell : LifeSpell) : Bool :=
  let usesTarget := spell.instructions.any fun instruction => decide (instruction.recipient = .target)
  !spell.instructions.isEmpty && (usesTarget == decide (spell.target ≠ .none))

inductive CardProfile where
  | basicLand (mana : ManaKind)
  | lifeSpell (spell : LifeSpell)
deriving DecidableEq, Repr

structure CatalogEntry where
  definitionId : String
  profile : CardProfile
deriving DecidableEq, Repr

def CardProfile.isSupported : CardProfile → Bool
  | .basicLand _ => true
  | .lifeSpell spell => spell.isSupported

def CardProfile.matchesObject (profile : CardProfile) (object : GameObject) : Bool :=
  match profile with
  | .basicLand _ =>
    decide (object.card.characteristics.cardTypes = ["Land"] ∧ object.zone ≠ .stack)
  | .lifeSpell spell =>
    let expected := match spell.speed with | .instant => "Instant" | .sorcery => "Sorcery"
    decide (object.card.characteristics.cardTypes = [expected] ∧ object.zone ≠ .battlefield)

end Mtg.Play
