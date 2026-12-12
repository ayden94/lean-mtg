import Mtg.Mechanics.Seats

namespace Mtg.Mechanics

inductive CombatKeyword where
  | haste | vigilance | defender | flying | reach | menace
  | firstStrike | doubleStrike | trample | deathtouch | indestructible | lifelink
deriving DecidableEq, Repr

/-- A projection of current battlefield characteristics, not printed values. -/
structure Combatant where
  object : ObjectId
  controller : Seat
  power : Int
  toughness : Int
  tapped : Bool := false
  summoningSick : Bool := false
  damage : Nat := 0
  keywords : List CombatKeyword := []
deriving DecidableEq, Repr

structure Attack where
  attacker : ObjectId
  defender : Seat
deriving DecidableEq, Repr

structure Block where
  blocker : ObjectId
  attacker : ObjectId
deriving DecidableEq, Repr

inductive CombatError where
  | wrongStep | invalidAttackers | invalidBlockers | invalidDamage
deriving DecidableEq, Repr

structure Engagement where
  attack : Attack
  blockers : List ObjectId := []
  wasBlocked : Bool := false
  defenderPresent : Bool := true
deriving DecidableEq, Repr

private def Combatant.has (creature : Combatant) (keyword : CombatKeyword) : Bool :=
  decide (keyword ∈ creature.keywords)

private def findCombatant (board : List Combatant) (id : ObjectId) : Option Combatant :=
  board.find? fun creature => decide (creature.object = id)

def declareAttackers (board : List Combatant) (active : Seat) (opponents : List Seat)
    (attacks : List Attack) : Except CombatError (List Engagement × List ObjectId) := do
  unless (attacks.map Attack.attacker).Nodup do throw .invalidAttackers
  let toTap ← attacks.filterMapM fun attack => do
    let some creature := findCombatant board attack.attacker | throw .invalidAttackers
    unless attack.defender ∈ opponents ∧ attack.defender ≠ active ∧ creature.controller = active do
      throw .invalidAttackers
    if creature.tapped || creature.has .defender ||
        (creature.summoningSick && !creature.has .haste) then throw .invalidAttackers
    return if creature.has .vigilance then none else some creature.object
  return (attacks.map fun attack => { attack }, toTap)

def declareBlockers (board : List Combatant) (defender : Seat) (combat : List Engagement)
    (blocks : List Block) : Except CombatError (List Engagement) := do
  unless (blocks.map Block.blocker).Nodup do throw .invalidBlockers
  for block in blocks do
    let some engagement := combat.find? fun e => decide (e.attack.attacker = block.attacker)
      | throw .invalidBlockers
    let some attacker := findCombatant board block.attacker | throw .invalidBlockers
    let some blocker := findCombatant board block.blocker | throw .invalidBlockers
    unless engagement.attack.defender = defender ∧ blocker.controller = defender do
      throw .invalidBlockers
    if blocker.tapped || (attacker.has .flying && !blocker.has .flying && !blocker.has .reach) then
      throw .invalidBlockers
  combat.mapM fun engagement => do
    if engagement.attack.defender ≠ defender then return engagement
    let ids := (blocks.filter fun b => decide (b.attacker = engagement.attack.attacker)).map
      Block.blocker
    if ids.length = 1 && (findCombatant board engagement.attack.attacker).any (·.has .menace) then
      throw .invalidBlockers
    return { engagement with blockers := ids, wasBlocked := !ids.isEmpty }

def removeFromCombat (combat : List Engagement) (id : ObjectId) : List Engagement :=
  (combat.filter fun engagement => decide (engagement.attack.attacker ≠ id)).map fun engagement =>
    { engagement with blockers := engagement.blockers.filter fun blocker => decide (blocker ≠ id) }

inductive CombatVictim where
  | player (seat : Seat)
  | creature (object : ObjectId)
deriving DecidableEq, Repr

structure CombatDamage where
  source : ObjectId
  victim : CombatVictim
  amount : Nat
deriving DecidableEq, Repr

inductive StrikeStep where
  | single | first | second (firstEligible : List ObjectId)
deriving DecidableEq, Repr

def firstStrikeParticipants (board : List Combatant) (participants : List ObjectId) : List ObjectId :=
  participants.filter fun id =>
    (findCombatant board id).any fun c => c.has .firstStrike || c.has .doubleStrike

private def StrikeStep.eligible (step : StrikeStep) (creature : Combatant) : Bool :=
  match step with
  | .single => true
  | .first => creature.has .firstStrike || creature.has .doubleStrike
  | .second firstEligible =>
    decide (creature.object ∉ firstEligible) || creature.has .doubleStrike

private def legalVictims (combat : List Engagement) (source : Combatant) : List CombatVictim :=
  match combat.find? (fun e => decide (e.attack.attacker = source.object)) with
  | some engagement =>
    let creatureVictims := engagement.blockers.map CombatVictim.creature
    let defender :=
      if engagement.defenderPresent then [CombatVictim.player engagement.attack.defender] else []
    if !engagement.wasBlocked then defender
    else if source.has .trample then defender ++ creatureVictims
    else creatureVictims
  | none =>
    (combat.filter fun engagement => decide (source.object ∈ engagement.blockers))
      |>.map fun engagement => .creature engagement.attack.attacker

private def assignedLethal (board : List Combatant) (batch : List CombatDamage)
    (id : ObjectId) : Bool :=
  (findCombatant board id).any fun blocker =>
    let incoming := batch.filter fun hit => decide (hit.victim = .creature id)
    let total := incoming.foldl (fun sum hit => sum + hit.amount) blocker.damage
    decide (blocker.toughness ≤ Int.ofNat total) ||
      incoming.any fun hit => (findCombatant board hit.source).any (·.has .deathtouch)

/-- The batch remains a proposal until every source's assignments are legal.
The caller commits the accepted batch without interleaving priority or SBAs. -/
def checkCombatDamage (board : List Combatant) (combat : List Engagement) (step : StrikeStep)
    (batch : List CombatDamage) (actor : Option Seat := none) : Except CombatError Unit := do
  let sources := board.filter fun creature => actor.all (· == creature.controller)
  unless (batch.map fun hit => (hit.source, hit.victim)).Nodup do throw .invalidDamage
  for hit in batch do
    let some source := findCombatant sources hit.source | throw .invalidDamage
    unless step.eligible source && hit.amount > 0 &&
      decide (hit.victim ∈ legalVictims combat source) do throw .invalidDamage
  for creature in sources do
    let victims := legalVictims combat creature
    let expected :=
      if step.eligible creature && !victims.isEmpty then creature.power.toNat else 0
    let assigned := batch.filter fun hit => decide (hit.source = creature.object)
    unless assigned.foldl (fun sum hit => sum + hit.amount) 0 = expected do throw .invalidDamage
    if assigned.any (fun hit => match hit.victim with | .player _ => true | _ => false) then
      if let some engagement := combat.find? (fun e => decide (e.attack.attacker = creature.object)) then
        if engagement.wasBlocked && !engagement.blockers.all (assignedLethal board batch) then
          throw .invalidDamage

inductive CombatCursor where
  | attackers
  | afterAttackers
  | blockers (remaining : List Seat)
  | afterBlockers
  | damage (step : StrikeStep)
  | afterDamage (next : Option StrikeStep)
  | endCombat
deriving DecidableEq, Repr

structure Combat where
  active : Seat
  opponents : List Seat
  declaredDefenders : List Seat := []
  engagements : List Engagement := []
  blocking : List ObjectId := []
  firstEligible : List ObjectId := []
  cursor : CombatCursor := .attackers
deriving DecidableEq, Repr

inductive CombatAction where
  | attack (actor : Seat) (attacks : List Attack)
  | block (actor : Seat) (blocks : List Block)
  | assign (damage : List CombatDamage)
  | endPriority
deriving DecidableEq, Repr

inductive CombatEvent where
  | tapAttackers (objects : List ObjectId)
  | dealDamage (batch : List CombatDamage)
deriving DecidableEq, Repr

def Combat.remove (combat : Combat) (id : ObjectId) : Combat :=
  { combat with
    engagements := removeFromCombat combat.engagements id
    blocking := combat.blocking.filter (· != id) }

-- A blocker remains in combat even when all of its damage recipients are gone.
def Combat.participants (combat : Combat) : List ObjectId :=
  combat.engagements.map (·.attack.attacker) ++ combat.blocking

def Combat.departure (combat : Combat) (seat : Seat) : Combat :=
  let cursor := match combat.cursor with
    | .blockers remaining =>
      let remaining := remaining.filter (· != seat)
      if remaining.isEmpty then .afterBlockers else .blockers remaining
    | cursor => cursor
  { combat with
    opponents := combat.opponents.filter (· != seat)
    engagements := combat.engagements.map fun e =>
      if e.attack.defender = seat then { e with defenderPresent := false } else e
    cursor }

-- endPriority is an engine signal after the roster has passed on an empty stack.
-- The host that owns priority also commits each emitted event before moving on.
def Combat.advance (combat : Combat) (board : List Combatant) (action : CombatAction) :
    Except CombatError (Combat × List CombatEvent) := do
  match combat.cursor, action with
  | .attackers, .attack actor attacks =>
    unless actor = combat.active do throw .invalidAttackers
    let (engagements, taps) ← declareAttackers board actor combat.opponents attacks
    let declaredDefenders := (attacks.map Attack.defender).eraseDups
    return ({ combat with engagements, declaredDefenders, cursor := .afterAttackers },
      [.tapAttackers taps])
  | .afterAttackers, .endPriority =>
    let defenders := combat.opponents.filter fun seat => decide (seat ∈ combat.declaredDefenders)
    let cursor :=
      if combat.declaredDefenders.isEmpty then CombatCursor.endCombat
      else if defenders.isEmpty then .afterBlockers
      else .blockers defenders
    return ({ combat with cursor }, [])
  | .blockers (defender :: rest), .block actor blocks =>
    unless actor = defender do throw .invalidBlockers
    let engagements ← declareBlockers board actor combat.engagements blocks
    let cursor := if rest.isEmpty then CombatCursor.afterBlockers else .blockers rest
    return ({ combat with
      engagements, blocking := combat.blocking ++ blocks.map Block.blocker,
      cursor }, [])
  | .afterBlockers, .endPriority =>
    let firstEligible := firstStrikeParticipants board combat.participants
    let cursor :=
      CombatCursor.damage (if firstEligible.isEmpty then .single else .first)
    return ({ combat with firstEligible, cursor }, [])
  | .damage step, .assign batch =>
    checkCombatDamage board combat.engagements step batch
    let next := match step with
      | .first => some (StrikeStep.second combat.firstEligible)
      | _ => none
    return ({ combat with firstEligible := [], cursor := .afterDamage next }, [.dealDamage batch])
  | .afterDamage next, .endPriority =>
    return ({ combat with cursor := next.map CombatCursor.damage |>.getD .endCombat }, [])
  | _, _ => throw .wrongStep

end Mtg.Mechanics
