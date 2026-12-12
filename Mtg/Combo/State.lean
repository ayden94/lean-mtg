import Mtg.Combo.Effect

namespace Mtg.Combo
open Mtg.Play (ManaKind PlayerMana ManaPool ManaCost Step Outcome)

inductive Victim where
  | player (id : PlayerId)
  | permanent (id : ObjectId)
deriving DecidableEq, Repr

inductive MoveCause where
  | effect
  | sacrifice
  | destroy
  | stateBased
deriving DecidableEq, Repr

inductive Event where
  | life (player : PlayerId) (effect : LifeEffect)
  | mana (player : PlayerId) (kind : ManaKind) (amount : Nat) (source : Option ObjectId)
  | tapped (object : ObjectId) (tap : Bool)
  | move (object : ObjectId) (destination : Destination) (controller : PlayerId) (cause : MoveCause)
  | token (controller : PlayerId) (definition : String)
  | counters (object : ObjectId) (kind : CounterKind) (amount : Nat) (remove : Bool)
  | damage (source : ObjectId) (victim : Victim) (amount : Nat)
  | none
deriving DecidableEq, Repr

structure RuleRef where
  source : ObjectId
  index : Nat
deriving DecidableEq, Repr

inductive Origin where
  | activated (definition : String) (index : Nat)
  | triggered (definition : String) (index : Nat)
deriving DecidableEq, Repr

structure Frame where
  origin : Origin
  context : Context
deriving DecidableEq, Repr

inductive Task where
  | execute (frame : Frame) (instruction : Nat) (tappedForMana : Bool := false)
  | propose (event : Event) (applied : List RuleRef := [])
deriving DecidableEq, Repr

structure Continuation where
  priority : PlayerId
  passed : Bool := false
  tasks : List Task := []
deriving DecidableEq, Repr

inductive Input where
  | replacement (actor : PlayerId) (options : List RuleRef)
  | orderTriggers (actor : PlayerId) (count : Nat)
  | optional (actor : PlayerId) (frame : Frame) (instruction : Nat)
deriving DecidableEq, Repr

inductive Cursor where
  | priority (player : PlayerId) (passed : Bool)
  | automatic (next : Continuation)
  | choose (input : Input) (next : Continuation)
  | stepEnded
  | gameOver (outcome : Outcome)
deriving DecidableEq, Repr

structure DamageMark where
  object : ObjectId
  amount : Nat
deriving DecidableEq, Repr

structure State where
  game : GameState
  active : PlayerId
  step : Step
  cursor : Cursor
  catalog : List Profile
  nextCardId : Nat
  mana : PlayerMana := PlayerMana.empty
  tapped : List ObjectId := []
  summoningSick : List ObjectId := []
  damage : List DamageMark := []
  stack : List Frame := []
  waiting : List Frame := []
deriving DecidableEq, Repr

def State.profile (s : State) (definitionId : String) : Option Profile :=
  s.catalog.find? fun entry => entry.definitionId == definitionId

def State.permanent (s : State) (id : ObjectId) : Option (GameObject × Profile) := do
  let object ← s.game.findObject id
  if object.zone ≠ .battlefield then none else
    return (object, ← s.profile object.card.definitionId)

def State.marked (s : State) (id : ObjectId) : Nat :=
  ((s.damage.find? fun mark => decide (mark.object = id)).map DamageMark.amount).getD 0

def CounterKind.count (kind : CounterKind) (counters : List Counter) : Nat :=
  ((counters.find? fun counter => counter.kind == kind.label).map Counter.amount).getD 0

def GameObject.counterAmount (object : GameObject) (kind : CounterKind) : Nat :=
  kind.count object.counters

def State.creature (s : State) (id : ObjectId) : Bool :=
  match s.permanent id with
  | some (_, profile) => decide (.creature ∈ profile.kinds)
  | none => false

def State.condition (s : State) (ctx : Context) : Condition → Bool
  | .always => true
  | .onBattlefield object =>
    (ctx.object object >>= s.permanent).isSome
  | .isTapped object =>
    (ctx.object object).any fun id => decide (id ∈ s.tapped)
  | .hasCounters object kind atLeast =>
    let counters := match object, ctx.death with
      | .source, some death => some death.counters
      | _, _ => (ctx.object object >>= s.permanent).map (GameObject.counters ∘ Prod.fst)
    counters.any fun list => decide (atLeast ≤ kind.count list)
  | .lifeAtLeast player amount => decide (Int.ofNat amount ≤ s.game.life.life (ctx.player player))

def Frame.instructions (s : State) (frame : Frame) : Option (List Instruction) :=
  match frame.origin with
  | .activated definition index => do
    let profile ← s.profile definition
    return (← profile.activated[index]?).effects
  | .triggered definition index => do
    let profile ← s.profile definition
    return (← profile.triggered[index]?).effects

def TargetRule.accepts (rule : TargetRule) (s : State) (target : Option ObjectId) : Bool :=
  match rule, target with
  | .none, Option.none => true
  | .permanent kinds, Option.some id =>
    (s.permanent id).any fun (_, profile) =>
      kinds.any fun kind => decide (kind ∈ profile.kinds)
  | _, _ => false

inductive Error where
  | invalidState
  | wrongCursor
  | wrongPlayer
  | invalidChoice
  | illegalAbility
  | illegalCost
  | illegalTarget
  | invalidTransition
  | primitive (error : TransitionError)
deriving DecidableEq, Repr

inductive Action where
  | pass (actor : PlayerId)
  | activate (actor : PlayerId) (source : ObjectId) (index : Nat)
      (target : Option ObjectId) (payment : ManaPool)
  | chooseReplacement (actor : PlayerId) (rule : RuleRef)
  | orderTriggers (actor : PlayerId) (bottomToTop : List Nat)
  | chooseOptional (actor : PlayerId) (take : Bool)
deriving DecidableEq, Repr

end Mtg.Combo
