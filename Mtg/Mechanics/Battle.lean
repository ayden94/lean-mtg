import Mtg.Mechanics.Layers

namespace Mtg.Mechanics

structure CombatPlayer where
  seat : Seat
  life : Int
deriving DecidableEq, Repr

structure PermanentStatus where
  object : ObjectId
  tapped : Bool := false
  summoningSick : Bool := false
  damage : Nat := 0
  dealtDeathtouch : Bool := false
deriving DecidableEq, Repr

structure Battlefield where
  printed : List Evaluated
  effects : List ContinuousEffect := []
  status : List PermanentStatus := []
  faceDown : List ObjectId := []
deriving DecidableEq, Repr

def Battlefield.statusOf (battlefield : Battlefield) (id : ObjectId) : PermanentStatus :=
  (battlefield.status.find? fun entry => decide (entry.object = id)).getD { object := id }

def Battlefield.evaluate (battlefield : Battlefield) : LayerResult :=
  let next := battlefield.effects.foldl (fun maxId effect =>
    max maxId (max effect.id effect.timestamp + 1)) 1
  let faced := battlefield.printed.filter (fun object => battlefield.faceDown.contains object.object)
  let overlays := faced.zipIdx.map fun (object, index) =>
    {
      id := next + index, timestamp := next + index, selector := .object object.object,
      changes := [.faceDown object.characteristics object.keywords object.text] : ContinuousEffect }
  evaluateLayers battlefield.printed (battlefield.effects ++ overlays)

def Battlefield.combatants (battlefield : Battlefield) : List Combatant :=
  battlefield.evaluate.evaluated.filterMap fun object => do
    if !object.characteristics.cardTypes.contains "Creature" then none else
      let power ← object.characteristics.power
      let toughness ← object.characteristics.toughness
      let status := battlefield.statusOf object.object
      some ⟨object.object, object.controller, power, toughness, status.tapped,
        status.summoningSick, status.damage, object.keywords⟩

private def Battlefield.updateStatus (battlefield : Battlefield) (id : ObjectId)
    (update : PermanentStatus → PermanentStatus) : Battlefield :=
  { battlefield with status := update (battlefield.statusOf id) ::
      battlefield.status.filter fun entry => decide (entry.object ≠ id) }

structure TokenTrigger where
  source : ObjectId
  controller : Seat
  token : TokenSpec
deriving DecidableEq, Repr

inductive BattleTrace where
  | combat (event : CombatEvent)
  | died (objects : List ObjectId)
  | lost (seats : List Seat)
  | queued (triggers : List TokenTrigger)
  | createdToken (object : ObjectId) (controller : Seat)
  | spellCast (handObject stackObject : ObjectId)
  | spellResolved (stackObject graveyardObject : ObjectId) (applied : Bool)
  | turnedUp (object : ObjectId)
  | transformed (object : ObjectId)
deriving DecidableEq, Repr

structure Battle where
  seats : List CombatPlayer
  field : Battlefield
  combat : Combat
  nextObjectId : Nat := 1
  waiting : List TokenTrigger := []
deriving DecidableEq, Repr

private def Battle.changeLife (battle : Battle) (seat : Seat) (delta : Int) : Battle :=
  { battle with seats := battle.seats.map fun player =>
    if player.seat = seat then { player with life := player.life + delta } else player }

private def Battle.deal (sources : List Combatant) (battle : Battle) (hit : CombatDamage) : Battle :=
  let source := sources.find? fun creature => decide (creature.object = hit.source)
  let lifelink := source.filter fun creature => creature.keywords.contains .lifelink
  let amount := Int.ofNat hit.amount
  let damaged := match hit.victim with
    | .player seat => battle.changeLife seat (-amount)
    | .creature id => { battle with field := battle.field.updateStatus id fun status =>
      { status with damage := status.damage + hit.amount
                    dealtDeathtouch := status.dealtDeathtouch ||
                      source.any (fun creature => creature.keywords.contains .deathtouch) } }
  match lifelink with
  | some creature => damaged.changeLife creature.controller amount
  | none => damaged

private def Battle.updateField (battle : Battle) (field : Battlefield) : Battle :=
  let before := battle.field.evaluate.evaluated
  let after := field.evaluate.evaluated
  -- Track control even for noncreatures: an object may become a creature later this turn.
  let changed := after.filterMap fun object => do
    let old ← before.find? (·.object == object.object)
    if old.controller != object.controller then some object.object else none
  let field := changed.foldl (fun field id => field.updateStatus id
    fun status => { status with summoningSick := true }) field
  let removed := battle.combat.participants.filter fun id =>
    changed.contains id || !(after.find? (·.object == id)).any fun object =>
      object.characteristics.cardTypes.contains "Creature" &&
        object.characteristics.power.isSome && object.characteristics.toughness.isSome
  { battle with field, combat := removed.foldl Combat.remove battle.combat }

private def Battlefield.remove (field : Battlefield) (ids : List ObjectId) : Battlefield :=
  { field with
    printed := field.printed.filter fun object => decide (object.object ∉ ids)
    faceDown := field.faceDown.filter fun object => decide (object ∉ ids)
    status := field.status.filter fun entry => decide (entry.object ∉ ids) }

-- In this battlefield model printed.controller is the original owner and
-- controller; control changes are represented only by continuous effects.
private def Battle.removeBatch (battle : Battle) (died : List ObjectId) (left : List Seat) :
    Battle :=
  let owned := battle.field.printed.filterMap fun object =>
    if object.controller ∈ left then some object.object else none
  let field := battle.field.remove (died ++ owned)
  let effects := field.effects.filter fun effect =>
    !(effect.changes.any fun change => match change with
      | .setController recipient => decide (recipient ∈ left)
      | _ => false)
  let remaining := battle.updateField { field with effects }
  { remaining with
    seats := remaining.seats.filter fun player => decide (player.seat ∉ left)
    combat := left.foldl Combat.departure remaining.combat
    waiting := remaining.waiting.filter fun trigger => decide (trigger.controller ∉ left) }

def Battle.departure (battle : Battle) (seat : Seat) : Battle :=
  battle.removeBatch [] [seat]

private def Battlefield.deathTriggers (field : Battlefield) (died : List ObjectId) :
    List TokenTrigger :=
  let before := field.evaluate.evaluated
  let victims := before.filter fun object => decide (object.object ∈ died)
  before.flatMap fun source => source.text.flatMap fun rule =>
    match rule with
    | .whenSubtypeDies subtype controlledOnly token =>
      victims.filterMap fun victim =>
        if victim.characteristics.cardTypes.contains "Creature" &&
          victim.characteristics.subtypes.contains subtype &&
          (!controlledOnly || decide (victim.controller = source.controller)) then
          some ⟨source.object, source.controller, token⟩
        else none

def Battle.settleBatch (battle : Battle) (lost : List Seat) : Battle × List BattleTrace :=
  let died := battle.field.combatants.filterMap fun creature =>
    let status := battle.field.statusOf creature.object
    if creature.toughness ≤ 0 ||
        (!creature.keywords.contains .indestructible &&
          (status.dealtDeathtouch || decide (creature.toughness ≤ Int.ofNat creature.damage))) then
      some creature.object
    else none
  let checked := { battle with field := { battle.field with
    status := battle.field.status.map fun entry => { entry with dealtDeathtouch := false } } }
  if died.isEmpty && lost.isEmpty then (checked, []) else
    let triggers := (battle.field.deathTriggers died).filter fun trigger =>
      decide (trigger.controller ∉ lost)
    let removed := checked.removeBatch died lost
    let events := (if died.isEmpty then [] else [.died died]) ++
      (if lost.isEmpty then [] else [.lost lost]) ++
      (if triggers.isEmpty then [] else [.queued triggers])
    ({ removed with waiting := removed.waiting ++ triggers }, events)

private def Battle.settleDamage (battle : Battle) : Nat → Battle × List BattleTrace
  | 0 => (battle, [])
  | fuel + 1 =>
    let (next, events) := battle.settleBatch []
    if events.isEmpty then (next, []) else
      let (settled, later) := next.settleDamage fuel
      (settled, events ++ later)

def Battle.settle (battle : Battle) : Battle × List BattleTrace :=
  battle.settleDamage (battle.field.printed.length + 1)

inductive BattleError where
  | invalidEffect | invalidAllocation | unsupportedTriggerOrder
deriving DecidableEq, Repr

def Battle.installEffect (battle : Battle) (effect : ContinuousEffect) :
    Except BattleError (Battle × List BattleTrace) := do
  unless !effect.changes.isEmpty && !battle.field.effects.any (·.id == effect.id) do
    throw .invalidEffect
  let changed := battle.updateField { battle.field with effects := battle.field.effects ++ [effect] }
  return changed.settle

def Battle.changeFacing (battle : Battle) (face : Evaluated) (concealed : Bool) :
    Battle × List BattleTrace :=
  let id := face.object
  let field := { battle.field with
    printed := battle.field.printed.map fun old =>
      if old.object == id then { face with controller := old.controller } else old
    faceDown := (if concealed then [id] else []) ++ battle.field.faceDown.filter (· != id) }
  (battle.updateField field).settle

-- This local operation represents resolution of a single ready trigger.
-- Scenarios requiring player-controlled stack ordering must use an explicit ordering boundary.
def Battle.resolveSingleTrigger (battle : Battle) :
    Except BattleError (Battle × List BattleTrace) := do
  let [trigger] := battle.waiting | throw .unsupportedTriggerOrder
  unless battle.field.printed.all (fun object => object.object.value < battle.nextObjectId) do
    throw .invalidAllocation
  let id : ObjectId := ⟨battle.nextObjectId⟩
  let token := trigger.token
  let entry : Evaluated := {
    object := id, controller := trigger.controller
    characteristics := {
      name := token.subtype, cardTypes := ["Creature"], subtypes := [token.subtype],
      colors := token.colors, power := some token.power, toughness := some token.toughness } }
  let field :=
    { battle.field with printed := battle.field.printed ++ [entry] }.updateStatus id
      fun status => { status with tapped := token.tapped, summoningSick := true }
  let changed := { battle.updateField field with
    nextObjectId := battle.nextObjectId + 1, waiting := [] }
  let (settled, events) := changed.settle
  return (settled, .createdToken id trigger.controller :: events)

/-- All assignments use the same source projection. Damage and lifelink
finish before the first state-based check, even when both sides are lethal. -/
def Battle.advanceCombat (battle : Battle) (action : CombatAction) :
    Except CombatError (Battle × List BattleTrace) := do
  let board := battle.field.combatants
  let (combat, events) ← battle.combat.advance board action
  let initial := { battle with combat }
  let (next, traces) := events.foldl (fun (current, traces) event =>
    match event with
    | .tapAttackers ids =>
      let field := ids.foldl (fun field id => field.updateStatus id
        fun status => { status with tapped := true }) current.field
      ({ current with field }, traces ++ [.combat event])
    | .dealDamage batch =>
      let damaged := batch.foldl (Battle.deal board) current
      (damaged, traces ++ [.combat event]))
    (initial, [])
  return (next, traces)

end Mtg.Mechanics
