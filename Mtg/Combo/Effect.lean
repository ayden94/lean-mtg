import Mtg.Play.Mana
import Mtg.Play.Turn
import Mtg.Rules.Move

namespace Mtg.Combo
open Mtg.Play

inductive ObjectRef where
  | source
  | target
deriving DecidableEq, Repr

inductive PlayerRef where
  | controller
  | opponent
  | fixed (player : PlayerId)
deriving DecidableEq, Repr

inductive Recipient where
  | player (ref : PlayerRef)
  | permanent (ref : ObjectRef)
deriving DecidableEq, Repr

inductive CounterKind where
  | plusOne
  | minusOne
deriving DecidableEq, Repr

def CounterKind.label : CounterKind → String
  | .plusOne => "+1/+1"
  | .minusOne => "-1/-1"

inductive Destination where
  | battlefield
  | ownerGraveyard
  | ownerHand
  | exile
deriving DecidableEq, Repr

inductive PermanentKind where
  | artifact
  | creature
  | enchantment
  | land
deriving DecidableEq, Repr

def PermanentKind.label : PermanentKind → String
  | .artifact => "Artifact"
  | .creature => "Creature"
  | .enchantment => "Enchantment"
  | .land => "Land"

inductive TargetRule where
  | none
  | permanent (kinds : List PermanentKind)
deriving DecidableEq, Repr

inductive Condition where
  | always
  | onBattlefield (object : ObjectRef)
  | isTapped (object : ObjectRef)
  | hasCounters (object : ObjectRef) (kind : CounterKind) (atLeast : Nat)
  | lifeAtLeast (player : PlayerRef) (amount : Nat)
deriving DecidableEq, Repr

inductive Effect where
  | life (player : PlayerRef) (effect : LifeEffect)
  | addMana (player : PlayerRef) (mana : ManaKind) (amount : Nat)
  | tap (object : ObjectRef)
  | untap (object : ObjectRef)
  | move (object : ObjectRef) (destination : Destination)
  | sacrifice (object : ObjectRef)
  | destroy (object : ObjectRef)
  | createToken (definition : String)
  | putCounters (object : ObjectRef) (kind : CounterKind) (amount : Nat)
  | removeCounters (object : ObjectRef) (kind : CounterKind) (amount : Nat)
  | damage (recipient : Recipient) (amount : Nat)
  | repeatDamage (recipient : Recipient)
deriving DecidableEq, Repr

structure Instruction where
  effect : Effect
  condition : Condition := .always
  optional : Bool := false
deriving DecidableEq, Repr

structure Cost where
  mana : ManaCost := ⟨0, ManaPool.empty⟩
  tap : Bool := false
  sacrifice : Bool := false
  counters : Option (CounterKind × Nat) := none
deriving DecidableEq, Repr

structure Activated where
  effects : List Instruction
  cost : Cost := {}
  target : TargetRule := .none
deriving DecidableEq, Repr

/-- This slice only has immediate mana abilities with a single unconditional
instruction adding mana to the controller. All other abilities use the stack. -/
def Activated.isManaAbility (ability : Activated) : Bool :=
  match ability.target, ability.effects with
  | .none, [⟨.addMana .controller _ _, .always, false⟩] => true
  | _, _ => false

inductive TriggerPattern where
  | damageToSource
  | sourceDies
  | otherCreatureEnters
deriving DecidableEq, Repr

structure Triggered where
  event : TriggerPattern
  effects : List Instruction
deriving DecidableEq, Repr

inductive Replacement where
  | increaseTappedMana (extraCopies : Nat)
  | fewerCreatureCounters (kind : CounterKind) (amount : Nat)
  | redirectControllerDamageToEnchanted
  | preventDamageToController
deriving DecidableEq, Repr

structure Profile where
  definitionId : String
  kinds : List PermanentKind
  baseToughness : Option Int := none
  indestructible : Bool := false
  token : Bool := false
  enchanted : Option ObjectId := none
  activated : List Activated := []
  triggered : List Triggered := []
  replacements : List Replacement := []
deriving DecidableEq, Repr

structure DeathOrigin where
  graveyardObject : ObjectId
  card : CardId
  counters : List Counter
deriving DecidableEq, Repr

structure Context where
  source : ObjectId
  controller : PlayerId
  target : Option ObjectId
  eventAmount : Nat := 0
  death : Option DeathOrigin := none
deriving DecidableEq, Repr

def Context.object (context : Context) : ObjectRef → Option ObjectId
  | .source => some context.source
  | .target => context.target

def Context.player (context : Context) : PlayerRef → PlayerId
  | .controller => context.controller
  | .opponent => context.controller.other
  | .fixed player => player

end Mtg.Combo
