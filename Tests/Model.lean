import Mtg

namespace Mtg.Tests

def fixtureObject (id : Nat) (owner : PlayerId) (zone : Zone) : GameObject :=
  { id := ⟨id⟩
    card := {
      id := ⟨100 + id⟩
      definitionId := s!"demo-{id}"
      owner := owner
      characteristics := {
        name := s!"Demo {id}"
        cardTypes := ["Creature"]
        power := some 2
        toughness := some 3 } }
    zone := zone
    controller := none }

def heldCreature : GameObject :=
  { (fixtureObject 4 .p2 .battlefield) with
    controller := some .p1
    counters := [⟨"charge", 2⟩] }

def fixtureState : GameState :=
  { life := ⟨20, 19⟩, nextObjectId := 8,
    objects := [fixtureObject 1 .p1 (.library .p1), heldCreature,
      fixtureObject 3 .p2 (.hand .p2), fixtureObject 2 .p1 (.library .p1),
      fixtureObject 5 .p1 (.hand .p1), fixtureObject 6 .p2 (.library .p2),
      fixtureObject 7 .p2 (.library .p2)] }

def toOwnerGraveyard : MoveAction :=
  ⟨⟨4⟩, .graveyard .p2, .top, none⟩

def shuffleP1 : ShuffleAction :=
  ⟨.p1, [⟨2⟩, ⟨1⟩]⟩

def idsIn (state : GameState) (zone : Zone) : List Nat :=
  (state.objectsIn zone).map fun object => object.id.value

def assertTrue (label : String) (condition : Bool) : IO Unit :=
  unless condition do
    throw (IO.userError label)

def requireStep (label : String) (result : Except TransitionError α) : IO α :=
  match result with
  | .ok success => pure success
  | .error reason => throw (IO.userError s!"{label}: unexpected {reprStr reason}")

private def isError (result : Except TransitionError α) (expected : TransitionError) : Bool :=
  match result with
  | .error reason => decide (reason = expected)
  | .ok _ => false

private def testValidity : IO Unit := do
  assertTrue "WellFormed: ordinary card state -> valid" (decide fixtureState.WellFormed)
  let duplicateId := { (fixtureObject 8 .p1 (.hand .p1)) with id := ⟨1⟩ }
  let duplicateCard := { (fixtureObject 1 .p1 (.hand .p1)) with id := ⟨8⟩ }
  let invalidCounter := { heldCreature with counters := [⟨"charge", 0⟩] }
  let duplicateCounter := { heldCreature with counters := [⟨"charge", 1⟩, ⟨"charge", 2⟩] }
  let invalidStates := [
    ("duplicate object ID", { fixtureState with objects := duplicateId :: fixtureState.objects }),
    ("duplicate physical card", { fixtureState with
      nextObjectId := 9
      objects := duplicateCard :: fixtureState.objects }),
    ("nonfresh allocator", { fixtureState with nextObjectId := 7 }),
    ("wrong owner zone", { fixtureState with objects := [fixtureObject 1 .p1 (.hand .p2)] }),
    ("missing controller", { fixtureState with objects := [fixtureObject 1 .p1 .battlefield] }),
    ("controller outside stack or battlefield", { fixtureState with
      objects := [{ (fixtureObject 1 .p1 (.hand .p1)) with controller := some .p1 }] }),
    ("zero counter", { fixtureState with objects := [invalidCounter] }),
    ("duplicate counter kind", { fixtureState with objects := [duplicateCounter] })]
  for (scenario, state) in invalidStates do
    assertTrue s!"WellFormed: {scenario} -> rejected" (!decide state.WellFormed)

private def testVisibility : IO Unit := do
  let p1 := fixtureState.viewFor .p1
  let p2 := fixtureState.viewFor .p2

  assertTrue "View: p1 -> only public objects and own hand"
    (decide (p1.visibleObjects.map (fun object => object.id.value) = [4, 5]))
  assertTrue "View: p2 -> only public objects and own hand"
    (decide (p2.visibleObjects.map (fun object => object.id.value) = [4, 3]))
  assertTrue "View: hidden counts -> both libraries and hands still counted"
    (decide (p1.playerOneLibrarySize = 2 ∧ p1.playerTwoLibrarySize = 2 ∧
      p1.playerOneHandSize = 1 ∧ p1.playerTwoHandSize = 1))

private def testMove : IO Unit := do
  let moved ← requireStep "move to owner's graveyard" (applyMove fixtureState toOwnerGraveyard)
  let expected := { heldCreature with
    id := ⟨8⟩
    zone := .graveyard .p2
    controller := none
    counters := [] }

  assertTrue "Move: cross-zone -> fresh object, same card, reset counters"
    (decide (moved.after.findObject ⟨8⟩ = some expected))
  assertTrue "Move: cross-zone -> old object removed and allocator advanced"
    (decide (moved.after.findObject ⟨4⟩ = none ∧ moved.after.nextObjectId = 9))
  assertTrue "Move: cross-zone -> event links both object IDs and physical card"
    (decide (moved.event = ⟨⟨4⟩, ⟨8⟩, ⟨104⟩, .battlefield, .graveyard .p2⟩))
  assertTrue "Move: controlled by opponent -> other objects and life unchanged"
    (decide (moved.after.objects.filter (fun object => decide (object.id ≠ (⟨8⟩ : ObjectId))) =
      fixtureState.objects.filter (fun object => decide (object.id ≠ (⟨4⟩ : ObjectId))) ∧
      moved.after.life = fixtureState.life ∧ moved.after.WellFormed))
  let bottom ← requireStep "move graveyard card to library bottom"
    (applyMove moved.after ⟨⟨8⟩, .library .p2, .bottom, none⟩)
  assertTrue "Move: to library bottom -> exact order and new ID"
    (decide (idsIn bottom.after (.library .p2) = [6, 7, 9]))
  let another ← requireStep "move another card to graveyard top"
    (applyMove moved.after ⟨⟨3⟩, .graveyard .p2, .top, none⟩)
  assertTrue "Move: occupied graveyard -> insert at top without changing existing order"
    (decide (idsIn another.after (.graveyard .p2) = [9, 8]))
  let onStack ← requireStep "move to stack with explicit controller"
    (applyMove fixtureState ⟨⟨1⟩, .stack, .top, some .p2⟩)
  assertTrue "Move: stack destination -> new controller distinct from persistent owner"
    (match onStack.after.findObject ⟨8⟩ with
      | some obj => decide (obj.controller = some .p2 ∧ obj.card.owner = .p1 ∧ obj.zone = .stack)
      | none => false)
  assertTrue "Move: stale prior ID -> object not found"
    (isError (applyMove moved.after toOwnerGraveyard) .objectNotFound)
  let invalidMoves : List (String × MoveAction) := [
    ("same zone", ⟨⟨4⟩, .battlefield, .top, some .p1⟩),
    ("wrong owner hand", ⟨⟨4⟩, .hand .p1, .top, none⟩),
    ("missing controller", ⟨⟨1⟩, .battlefield, .top, none⟩),
    ("controller in graveyard", ⟨⟨4⟩, .graveyard .p2, .top, some .p1⟩),
    ("bottom of stack", ⟨⟨1⟩, .stack, .bottom, some .p1⟩)]
  for (scenario, action) in invalidMoves do
    assertTrue s!"Move: {scenario} -> invalid move" (isError (applyMove fixtureState action) .invalidMove)

private def testShuffleAndReplay : IO Unit := do
  let shuffled ← requireStep "shuffle p1" (applyShuffle fixtureState shuffleP1)
  assertTrue "Shuffle: recorded outcome -> exact library order"
    (decide (idsIn shuffled.after (.library .p1) = [2, 1]))
  assertTrue "Shuffle: recorded outcome -> other zones and allocator unchanged"
    (decide (idsIn shuffled.after (.library .p2) = [6, 7] ∧
      shuffled.after.objectsIn .battlefield = fixtureState.objectsIn .battlefield ∧
      shuffled.after.nextObjectId = 8 ∧ shuffled.after.life = fixtureState.life ∧
      shuffled.after.WellFormed))
  let invalidOrders : List (String × List ObjectId) :=
    [("duplicate", [⟨1⟩, ⟨1⟩]), ("missing", [⟨1⟩]), ("foreign", [⟨1⟩, ⟨6⟩])]
  for (scenario, order) in invalidOrders do
    assertTrue s!"Shuffle: {scenario} object ID -> rejected"
      (isError (applyShuffle fixtureState ⟨.p1, order⟩) .invalidShuffle)
  let empty : GameState := ⟨⟨20, 20⟩, 0, []⟩
  let noCards ← requireStep "empty library shuffle" (applyShuffle empty ⟨.p1, []⟩)
  assertTrue "Shuffle: empty library -> unchanged" (decide (noCards.after = empty))
  let single : GameState := ⟨⟨20, 20⟩, 2, [fixtureObject 1 .p1 (.library .p1)]⟩
  let oneCard ← requireStep "single card shuffle" (applyShuffle single ⟨.p1, [⟨1⟩]⟩)
  assertTrue "Shuffle: single-card library -> unchanged" (decide (oneCard.after = single))
  let moved ← requireStep "move after shuffle" (applyMove shuffled.after toOwnerGraveyard)
  let replayed := replay fixtureState [.shuffle shuffleP1, .move toOwnerGraveyard]
  assertTrue "Replay: ordered input -> same final state and chronological events as individual steps"
    (match replayed with
      | .ok result => decide (result.state = moved.after ∧
          result.events = [.shuffled shuffled.event, .moved moved.event])
      | .error _ => false)
  assertTrue "Replay: failing second action -> exact error index without partial result"
    (match replay fixtureState [.move toOwnerGraveyard, .move toOwnerGraveyard] with
      | .error reason => decide (reason.actionIndex = 1 ∧ reason.reason = .objectNotFound)
      | .ok _ => false)

def runModelTests : IO Unit := do
  testValidity
  testVisibility
  testMove
  testShuffleAndReplay
  IO.println "Passed M1 state validity, visibility, move, shuffle and replay regression groups."

end Mtg.Tests
