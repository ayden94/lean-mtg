import Mtg.Combo.State

namespace Mtg.Combo
open Mtg.Play (ManaPool)

structure Applied where
  state : State
  event : Event
  movement : Option MoveEvent := none
deriving DecidableEq, Repr

def Event.affected (s : State) : Event → Option PlayerId
  | .life player _ | .mana player .. | .token player _ => some player
  | .damage _ (.player player) _ => some player
  | .tapped id _ | .move id .. | .counters id .. | .damage _ (.permanent id) _ => do
    let obj ← s.game.findObject id
    return obj.controller.getD obj.card.owner
  | .none => Option.none

def Effect.propose (effect : Effect) (ctx : Context) (tappedForMana : Bool) : Event :=
  let onObject ref mk := (ctx.object ref).elim .none mk
  let damage (amount : Nat) : Recipient → Event
    | .player ref => .damage ctx.source (.player (ctx.player ref)) amount
    | .permanent ref => onObject ref (fun id => .damage ctx.source (.permanent id) amount)
  match effect with
  | .life ref effect => .life (ctx.player ref) effect
  | .addMana ref kind amount =>
    .mana (ctx.player ref) kind amount (if tappedForMana then some ctx.source else none)
  | .tap ref => onObject ref (fun id => .tapped id true)
  | .untap ref => onObject ref (fun id => .tapped id false)
  | .move ref zone =>
    let object := match ref, ctx.death with
      | .source, some death => some death.graveyardObject
      | _, _ => ctx.object ref
    object.elim .none (fun id => .move id zone ctx.controller .effect)
  | .sacrifice ref => onObject ref (fun id => .move id .ownerGraveyard ctx.controller .sacrifice)
  | .destroy ref => onObject ref (fun id => .move id .ownerGraveyard ctx.controller .destroy)
  | .createToken definition => .token ctx.controller definition
  | .putCounters ref kind amount => onObject ref (fun id => .counters id kind amount false)
  | .removeCounters ref kind amount => onObject ref (fun id => .counters id kind amount true)
  | .damage recipient amount => damage amount recipient
  | .repeatDamage recipient => damage ctx.eventAmount recipient

private def moveDestination (obj : GameObject) : Destination → Zone
  | .battlefield => .battlefield
  | .ownerGraveyard => .graveyard obj.card.owner
  | .ownerHand => .hand obj.card.owner
  | .exile => .exile

def State.forgetPermanent (s : State) (id : ObjectId) : State :=
  { s with
    tapped := s.tapped.filter fun other => decide (other ≠ id)
    summoningSick := s.summoningSick.filter fun other => decide (other ≠ id)
    damage := s.damage.filter fun mark => decide (mark.object ≠ id) }

private def applyMovement (s : State) (event : Event) (id : ObjectId) (destination : Destination)
    (controller : PlayerId) (cause : MoveCause) : Except Error Applied := do
  let some obj := s.game.findObject id | return ⟨s, .none, none⟩
  let some profile := s.profile obj.card.definitionId | throw .invalidTransition
  let dest := moveDestination obj destination
  if dest = .battlefield && profile.enchanted.isSome && obj.zone ≠ .battlefield then
    throw .invalidTransition
  if obj.zone = dest || (profile.token && obj.zone != .battlefield) then
    return ⟨s, .none, none⟩
  if cause = .sacrifice && (obj.zone != .battlefield || obj.controller != some controller) then
    return ⟨s, .none, none⟩
  if cause = .destroy && (obj.zone != .battlefield || profile.indestructible) then
    return ⟨s, .none, none⟩
  let newController := if dest.hasController then some controller else none
  let result ← (applyMove s.game ⟨id, dest, .top, newController⟩).mapError Error.primitive
  let forget := s.forgetPermanent id
  let sick := if dest = .battlefield && decide (.creature ∈ profile.kinds)
    then result.event.newId :: forget.summoningSick else forget.summoningSick
  return ⟨{ forget with game := result.after, summoningSick := sick }, event, some result.event⟩

private def setCounters (s : State) (obj : GameObject) (kind : CounterKind)
    (amount : Nat) : State :=
  let others := obj.counters.filter fun counter => counter.kind != kind.label
  let counters := if amount = 0 then others else ⟨kind.label, amount⟩ :: others
  { s with game := { s.game with objects := s.game.objects.map fun current =>
    if current.id = obj.id then { current with counters := counters } else current } }

private def applyToken (s : State) (event : Event) (player : PlayerId) (definition : String) :
    Except Error Applied := do
  let some profile := s.profile definition | throw .invalidTransition
  unless profile.token do throw .invalidTransition
  let id : ObjectId := ⟨s.game.nextObjectId⟩
  let card : PhysicalCard := {
    id := ⟨s.nextCardId⟩
    definitionId := definition
    owner := player
    characteristics := {
      name := definition
      cardTypes := profile.kinds.map PermanentKind.label
      toughness := profile.baseToughness } }
  let obj : GameObject := ⟨id, card, .battlefield, some player, []⟩
  let updated := { s.game with
    objects := obj :: s.game.objects
    nextObjectId := s.game.nextObjectId + 1 }
  let sick := if decide (.creature ∈ profile.kinds)
    then id :: s.summoningSick else s.summoningSick
  return ⟨{ s with game := updated, nextCardId := s.nextCardId + 1, summoningSick := sick },
    event, none⟩

private def applyDamage (s : State) (event : Event) (victim : Victim) (amount : Nat) : Applied :=
  if amount = 0 then ⟨s, .none, none⟩ else
  match victim with
  | .player id =>
    ⟨{ s with game := { s.game with life := applyLifeEffect s.game.life id (.loseLife amount) } },
      event, none⟩
  | .permanent id =>
    if s.creature id then
      let rest := s.damage.filter fun mark => decide (mark.object ≠ id)
      ⟨{ s with damage := ⟨id, s.marked id + amount⟩ :: rest }, event, none⟩
    else ⟨s, .none, none⟩

def commitEvent (s : State) (event : Event) : Except Error Applied :=
  match event with
  | .none => .ok ⟨s, .none, none⟩
  | .life id effect =>
    .ok ⟨{ s with game := { s.game with life := applyLifeEffect s.game.life id effect } }, event, none⟩
  | .mana id kind amount _ =>
    .ok ⟨{ s with mana := s.mana.set id ((s.mana.get id).add amount kind) }, event, none⟩
  | .tapped id tap =>
    if (s.permanent id).isNone || (tap == decide (id ∈ s.tapped)) then .ok ⟨s, .none, none⟩
    else
      let tapped := if tap then id :: s.tapped else s.tapped.filter fun other => decide (other ≠ id)
      .ok ⟨{ s with tapped := tapped }, event, none⟩
  | .move id dest controller cause => applyMovement s event id dest controller cause
  | .token player definition => applyToken s event player definition
  | .counters id kind amount remove =>
    match s.permanent id with
    | some (obj, _) =>
      let before := GameObject.counterAmount obj kind
      let changed := if remove then min before amount else amount
      let after := if remove then before - changed else before + changed
      if changed = 0 then .ok ⟨s, .none, none⟩
      else .ok ⟨setCounters s obj kind after, .counters id kind changed remove, none⟩
    | none => .ok ⟨s, .none, none⟩
  | .damage _ victim amount => .ok (applyDamage s event victim amount)

end Mtg.Combo
