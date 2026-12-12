import Mtg.Mechanics.Layers

namespace Mtg.Mechanics

structure Face where
  characteristics : Characteristics
  keywords : List CombatKeyword := []
  text : List RuleText := []
deriving DecidableEq, Repr

inductive FaceLayout where
  | single
  | transforming (back : Face)
  | modal (back : Face)
deriving DecidableEq, Repr

structure FaceDefinition where
  front : Face
  layout : FaceLayout := .single
deriving DecidableEq, Repr

inductive FaceOrientation where
  | front | back | down (visible : Face)
deriving DecidableEq, Repr

inductive FaceZone where
  | battlefield | stack | elsewhere
deriving DecidableEq, Repr

structure FacedObject where
  id : ObjectId
  controller : Seat
  definition : FaceDefinition
  zone : FaceZone
  orientation : FaceOrientation := .front
deriving DecidableEq, Repr

inductive FaceError where
  | wrongZone | wrongController | wrongFace | unsupportedFace
deriving DecidableEq, Repr

def Face.unnamedCreature : Face :=
  { characteristics := { name := "", cardTypes := ["Creature"], power := some 2, toughness := some 2 } }

private def FaceLayout.back : FaceLayout → Option Face
  | .single => none
  | .transforming back | .modal back => some back

private def Face.canBePermanent (face : Face) : Bool :=
  !face.characteristics.cardTypes.any (fun kind => kind == "Instant" || kind == "Sorcery")

def FacedObject.activeFace (object : FacedObject) : Option Face :=
  if object.zone = .elsewhere then some object.definition.front else
  match object.orientation with
  | .front => some object.definition.front
  | .back => object.definition.layout.back
  | .down visible => some visible

def FacedObject.publicCharacteristics (object : FacedObject) : Option Evaluated := do
  if object.zone = .elsewhere then none else
    let face ← object.activeFace
    return ⟨object.id, object.controller, face.characteristics, face.keywords, face.text⟩

def FacedObject.inspectDefinition (object : FacedObject) (viewer : Seat) : Option FaceDefinition :=
  if object.zone = .elsewhere then none else
    match object.orientation with
    | .down _ => if viewer = object.controller then some object.definition else none
    | _ => some object.definition

def FacedObject.turnDown (object : FacedObject) (visible : Face := Face.unnamedCreature) :
    Except FaceError FacedObject := do
  unless object.zone = .battlefield do throw .wrongZone
  match object.definition.layout, object.orientation with
  | .single, .front => return { object with orientation := .down visible }
  | _, _ => throw .wrongFace

-- An owning effect calls this after checking the permission and paying its cost.
def FacedObject.turnUp (object : FacedObject) (actor : Seat) : Except FaceError FacedObject := do
  unless object.zone = .battlefield do throw .wrongZone
  unless actor = object.controller do throw .wrongController
  let .down _ := object.orientation | throw .wrongFace
  unless object.definition.front.canBePermanent do throw .unsupportedFace
  return { object with orientation := .front }

def FacedObject.transform (object : FacedObject) : Except FaceError FacedObject :=
  if object.zone ≠ .battlefield then .error .wrongZone
  else match object.definition.layout, object.orientation with
    | .transforming back, .front =>
      if back.canBePermanent then .ok { object with orientation := .back } else .error .unsupportedFace
    | .transforming _, .back =>
      if object.definition.front.canBePermanent then .ok { object with orientation := .front }
      else .error .unsupportedFace
    | _, _ => .error .wrongFace

def FacedObject.chooseSpellFace (object : FacedObject) (useBack : Bool) :
    Except FaceError FaceOrientation :=
  if object.zone ≠ .elsewhere then .error .wrongZone
  else if !useBack then .ok .front
  else match object.definition.layout with
    | .modal _ => .ok .back
    | _ => .error .wrongFace

def LayerResult.copyModification (result : LayerResult) (fromObject : ObjectId) :
    Option Modification := do
  let copied ← result.copiable.find? fun object => decide (object.object = fromObject)
  return .copy copied.characteristics copied.keywords copied.text

theorem FacedObject.transform_preservesObject (object changed : FacedObject)
    (transformed : object.transform = .ok changed) : changed.id = object.id := by
  unfold transform at transformed
  split at transformed
  · contradiction
  · split at transformed
    · split at transformed <;> simp_all <;> cases transformed <;> rfl
    · split at transformed <;> simp_all <;> cases transformed <;> rfl
    · contradiction

end Mtg.Mechanics
