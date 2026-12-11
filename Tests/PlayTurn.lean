import Tests.PlayFixture

namespace Mtg.Tests.M2
open Mtg.Play

private def testStateValidation : IO Unit := do
  assertTrue "M2 fixture -> structurally valid" (decide fixture.WellFormed)
  let invalidStates := [
    ("priority during untap", { fixture with turn := { fixture.turn with step := .untap } }),
    ("first-turn draw step", { fixture with turn := ⟨1, .p1, .draw, false⟩ }),
    ("stale tapped ID", { fixture with tapped := [⟨99⟩] }),
    ("stack metadata mismatch", { fixture with stack := [⟨⟨2⟩, some .p2⟩] }),
    ("resolve cursor with empty stack", { fixture with cursor := .resolveTop }),
    ("cast cursor with missing source", { fixture with cursor := .chooseCast .p1 ⟨99⟩ false }),
    ("unknown catalog", { fixture with catalog := [] }),
    ("duplicate catalog", { fixture with catalog := ⟨"swamp", .basicLand .black⟩ :: catalog }),
    ("pre-priority lethal state", { fixture with game := { fixture.game with life := ⟨0, 20⟩ } })]
  for (label, state) in invalidStates do
    assertTrue s!"M2 invalid snapshot: {label}" (isError (advance state 1) .invalidState)

private def testFirstTurn : IO Unit := do
  let start := { fixture with
    turn := ⟨1, .p1, .untap, false⟩
    cursor := .beginStep
    tapped := [⟨4⟩, ⟨6⟩] }
  let unchanged ← resume start 0
  assertTrue "Fuel zero: automatic cursor -> unchanged suspended state"
    (decide (unchanged.state = start ∧ unchanged.status = .suspended ∧ unchanged.events = []))
  let untap ← resume unchanged.state 1
  assertTrue "Untap: active lands only -> upkeep begins without priority"
    (decide (untap.state.tapped = [⟨6⟩] ∧ untap.state.turn.step = .upkeep ∧
      untap.state.cursor = .beginStep ∧ untap.status = .suspended))
  let upkeep ← resume untap.state
  assertTrue "Upkeep starts -> active player receives priority after SBA"
    (decide (upkeep.state.cursor = .priority .p1 false ∧ upkeep.status = .inputRequired))
  let main ← passPair upkeep.state .p1
  assertTrue "First-turn upkeep passes -> whole draw step skipped"
    (decide (main.state.turn.step = .precombatMain ∧ idsIn main.state (.library .p1) = [8, 9] ∧
      main.state.game.nextObjectId = 20))

private def testEmptyCombatAndMana : IO Unit := do
  let start := { fixture with mana := ⟨blackCost, whiteCost⟩ }
  let p2 ← act start (.pass .p1)
  assertTrue "First pass: retains mana and passes to opponent"
    (decide (p2.state.cursor = .priority .p2 true ∧ p2.state.mana = start.mana))
  let beginning ← act p2.state (.pass .p2)
  assertTrue "Second empty pass: enters beginning of combat, empties both pools"
    (decide (beginning.state.turn.step = .beginningCombat ∧
      beginning.state.mana = PlayerMana.empty ∧ beginning.state.cursor = .priority .p1 false))
  let attackers ← passPair beginning.state .p1
  let combatEnd ← passPair attackers.state .p1
  let main ← passPair combatEnd.state .p1
  assertTrue "Empty combat: attackers -> end combat -> postcombat main"
    (decide (attackers.state.turn.step = .declareAttackers ∧
      combatEnd.state.turn.step = .endCombat ∧ main.state.turn.step = .postcombatMain))

private def testDrawAndCleanup : IO Unit := do
  let drawing := { fixture with turn := { fixture.turn with step := .draw }, cursor := .beginStep }
  let drew ← resume drawing
  assertTrue "Draw step: draws first library card with fresh object ID before priority"
    (decide (idsIn drew.state (.library .p1) = [9] ∧
      (idsIn drew.state (.hand .p1)).head? = some 20 ∧ drew.state.cursor = .priority .p1 false))
  let emptyLibrary := { drawing with
    game := { drawing.game with
      objects := drawing.game.objects.filter fun object => decide (object.zone ≠ .library .p1) } }
  let failed ← resume emptyLibrary 1
  assertTrue "Draw failure: records attempt before SBA without awarding priority"
    (decide (failed.state.failedDraw = some .p1 ∧ failed.state.cursor = .checkSba .p1 false ∧
      failed.status = .suspended))
  let terminal ← resume failed.state
  assertTrue "Draw failure: SBA -> other player wins"
    (decide (terminal.state.cursor = .gameOver (.winner .p2) ∧ terminal.status = .gameOver))
  let extras := (List.range 9).map fun n => makeCard (n + 1) .p1 (.hand .p1) ("swamp", "Land")
  let cleanup := { fixture with
    game := ⟨⟨20, 20⟩, 20, extras⟩
    turn := ⟨2, .p1, .cleanup, true⟩
    cursor := .beginStep }
  let requested ← resume cleanup
  assertTrue "Cleanup: nine cards -> choice to discard exactly two, not priority"
    (decide (requested.state.cursor = .chooseDiscard .p1 2 ∧ requested.status = .choiceRequired))
  assertTrue "Cleanup: duplicate choice rejected"
    (isError (perform requested.state (.discard .p1 [⟨1⟩, ⟨1⟩]) 10) .invalidDiscard)
  assertTrue "Cleanup: wrong chooser rejected"
    (isError (perform requested.state (.discard .p2 [⟨1⟩, ⟨2⟩]) 10) .wrongPlayer)
  let next ← act requested.state (.discard .p1 [⟨1⟩, ⟨2⟩])
  assertTrue "Cleanup choice: discards two, changes active player and resets land allowance"
    (decide ((idsIn next.state (.hand .p1)).length = 7 ∧
      idsIn next.state (.graveyard .p1) = [21, 20] ∧
      next.state.turn = ⟨3, .p2, .upkeep, false⟩ ∧ next.state.cursor = .priority .p2 false))

def runTurnTests : IO Unit := do
  testStateValidation
  testFirstTurn
  testEmptyCombatAndMana
  testDrawAndCleanup
  IO.println "Passed M2 turn, priority handoff, draw, cleanup and validity regressions."

end Mtg.Tests.M2
