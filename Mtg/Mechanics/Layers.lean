import Mtg.Mechanics.Combat

namespace Mtg.Mechanics

inductive Layer where
  | copy | faceDown | control | text | types | colors | abilities
  | defineStats | setStats | adjustStats | switchStats
deriving DecidableEq, Repr

structure TokenSpec where
  subtype : String
  colors : List Color
  power : Int
  toughness : Int
  tapped : Bool := false
deriving DecidableEq, Repr

inductive RuleText where
  | whenSubtypeDies (subtype : String) (controlledOnly : Bool) (token : TokenSpec)
deriving DecidableEq, Repr

private def RuleText.replaceSubtype (old new : String) : RuleText → RuleText
  | .whenSubtypeDies subtype controlledOnly token =>
    .whenSubtypeDies (if subtype = old then new else subtype) controlledOnly
      { token with subtype := if token.subtype = old then new else token.subtype }

structure Evaluated where
  object : ObjectId
  controller : Seat
  characteristics : Characteristics
  keywords : List CombatKeyword := []
  text : List RuleText := []
deriving DecidableEq, Repr

inductive Selector where
  | object (id : ObjectId)
  | controlledBy (controller : Seat)
  | hasType (cardType : String)
  | hasSubtype (subtype : String)
  | hasColor (color : Color)
  | both (left right : Selector)
deriving DecidableEq, Repr

def Selector.matches (object : Evaluated) : Selector → Bool
  | .object id => decide (object.object = id)
  | .controlledBy seat => decide (object.controller = seat)
  | .hasType cardType => object.characteristics.cardTypes.contains cardType
  | .hasSubtype subtype => object.characteristics.subtypes.contains subtype
  | .hasColor color => decide (color ∈ object.characteristics.colors)
  | .both left right => left.matches object && right.matches object

inductive Modification where
  | copy (characteristics : Characteristics) (keywords : List CombatKeyword) (text : List RuleText)
  | faceDown (characteristics : Characteristics) (keywords : List CombatKeyword) (text : List RuleText)
  | setController (controller : Seat)
  | replaceSubtype (old new : String)
  | addType (cardType : String)
  | setColors (colors : List Color)
  | setKeywords (keywords : List CombatKeyword)
  | grantKeyword (keyword : CombatKeyword)
  | defineStats (power toughness : Int)
  | setStats (power toughness : Int)
  | adjustStats (power toughness : Int)
  | switchStats
deriving DecidableEq, Repr

def Modification.layer : Modification → Layer
  | .copy .. => .copy
  | .faceDown .. => .faceDown
  | .setController _ => .control
  | .replaceSubtype .. => .text
  | .addType _ => .types
  | .setColors _ => .colors
  | .setKeywords _ | .grantKeyword _ => .abilities
  | .defineStats .. => .defineStats
  | .setStats .. => .setStats
  | .adjustStats .. => .adjustStats
  | .switchStats => .switchStats

private def Modification.apply (change : Modification) (object : Evaluated) : Evaluated :=
  let base := object.characteristics
  match change with
  | .copy characteristics keywords text | .faceDown characteristics keywords text =>
    { object with characteristics, keywords, text }
  | .setController controller => { object with controller }
  | .replaceSubtype old new =>
    { object with
      text := object.text.map (RuleText.replaceSubtype old new)
      characteristics := { base with
        subtypes := (base.subtypes.map fun subtype => if subtype = old then new else subtype).eraseDups } }
  | .addType cardType =>
    { object with characteristics := { base with cardTypes := (base.cardTypes ++ [cardType]).eraseDups } }
  | .setColors colors => { object with characteristics := { base with colors } }
  | .setKeywords keywords => { object with keywords }
  | .grantKeyword keyword => { object with keywords := (object.keywords ++ [keyword]).eraseDups }
  | .defineStats power toughness | .setStats power toughness =>
    { object with characteristics := { base with power := some power, toughness := some toughness } }
  | .adjustStats power toughness =>
    { object with characteristics := { base with
        power := base.power.map (· + power), toughness := base.toughness.map (· + toughness) } }
  | .switchStats => { object with characteristics := { base with
      power := base.toughness, toughness := base.power } }

structure ContinuousEffect where
  id : Nat
  timestamp : Nat
  characteristicDefining : Bool := false
  source : Option ObjectId := none
  selector : Selector
  changes : List Modification
deriving DecidableEq, Repr

structure LayerResult where
  copiable : List Evaluated
  evaluated : List Evaluated
deriving DecidableEq, Repr

private abbrev LockedTargets := List (Nat × List ObjectId)

private def ContinuousEffect.targets (effect : ContinuousEffect) (board : List Evaluated)
    (locked : LockedTargets) : Option (List ObjectId) :=
  match locked.lookup effect.id with
  | some ids => some ids
  | none =>
    if effect.source.all (fun source => board.any fun object => decide (object.object = source)) then
      some ((board.filter effect.selector.matches).map Evaluated.object)
    else none

private def ContinuousEffect.apply (effect : ContinuousEffect) (layer : Layer)
    (board : List Evaluated) (targets : List ObjectId) : List Evaluated :=
  let changes := effect.changes.filter fun change => decide (change.layer = layer)
  board.map fun object =>
    if object.object ∈ targets then changes.foldl (fun current change => change.apply current) object
    else object

private def textFootprint (old : String) (object : Evaluated) :
    Bool × List (Bool × Bool) :=
  (object.characteristics.subtypes.contains old, object.text.map fun rule =>
    match rule with
    | .whenSubtypeDies subtype _ token => (subtype == old, token.subtype == old))

private def dependsOn (layer : Layer) (board : List Evaluated) (locked : LockedTargets)
    (dependent prerequisite : ContinuousEffect) : Bool :=
  dependent.id != prerequisite.id &&
    dependent.characteristicDefining == prerequisite.characteristicDefining &&
    (prerequisite.targets board locked).any fun targets =>
      let changed := prerequisite.apply layer board targets
      let beforeTargets := dependent.targets board locked
      beforeTargets != dependent.targets changed locked ||
        (layer == .text && beforeTargets.any fun selected =>
          dependent.changes.any fun modification =>
            match modification with
            | .replaceSubtype old _ =>
              let footprint := fun (state : List Evaluated) =>
                (state.filter fun object => decide (object.object ∈ selected)).map (textFootprint old)
              footprint board != footprint changed
            | _ => false)

private def dependencyPath (edges : ContinuousEffect → ContinuousEffect → Bool)
    (effects : List ContinuousEffect) (target : ContinuousEffect) :
    Nat → List ContinuousEffect → Bool
  | 0, _ => false
  | fuel + 1, frontier =>
    let next := effects.filter fun effect => frontier.any fun origin => edges origin effect
    next.any (·.id == target.id) ||
      (!next.isEmpty && dependencyPath edges effects target fuel next)

private def runLayer (layer : Layer) (fuel : Nat) (pending : List ContinuousEffect)
    (board : List Evaluated) (locked : LockedTargets) : List Evaluated × LockedTargets :=
  match fuel, pending with
  | 0, _ | _, [] => (board, locked)
  | fuel + 1, first :: rest =>
    let edges := dependsOn layer board locked
    let ready := (first :: rest).find? fun effect =>
      !(first :: rest).any fun prerequisite =>
        edges effect prerequisite && !dependencyPath edges pending effect pending.length [prerequisite]
    let next := ready.getD first
    let remaining := pending.filter fun effect => effect.id != next.id
    match next.targets board locked with
    | none => runLayer layer fuel remaining board locked
    | some targets =>
      runLayer layer fuel remaining (next.apply layer board targets) ((next.id, targets) :: locked)

private def effectsAt (layer : Layer) (effects : List ContinuousEffect) :
    List ContinuousEffect :=
  (effects.filter fun effect => effect.changes.any fun change => decide (change.layer = layer))
    |>.mergeSort fun left right =>
      if left.characteristicDefining != right.characteristicDefining then left.characteristicDefining
      else decide (left.timestamp ≤ right.timestamp)

def evaluateLayers (base : List Evaluated) (effects : List ContinuousEffect) : LayerResult :=
  let apply (current : List Evaluated × LockedTargets) (layer : Layer) :=
    let pending := effectsAt layer effects
    runLayer layer pending.length pending current.1 current.2
  let copiable := ([Layer.copy, .faceDown] : List Layer).foldl apply (base, [])
  let (evaluated, _) := ([Layer.control, .text, .types, .colors, .abilities, .defineStats,
    .setStats, .adjustStats, .switchStats] : List Layer).foldl apply copiable
  { copiable := copiable.1, evaluated }

end Mtg.Mechanics
