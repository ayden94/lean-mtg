import Tests.PlayFixture

namespace Mtg.Tests.M2
open Mtg.Play

private def testLandAndMana : IO Unit := do
  let cost : ManaCost := ⟨1, blackCost⟩
  let pool : ManaPool := { white := 2, black := 1 }
  assertTrue "Mana cost: total amount alone cannot replace a required color"
    (!decide (cost.Accepts pool { white := 2 }))
  assertTrue "Mana cost: overpayment is not exact payment"
    (!decide (cost.Accepts pool { white := 2, black := 1 }))
  assertTrue "Mana cost: correct colored plus generic payment"
    (decide (cost.Accepts pool { white := 1, black := 1 }))
  assertTrue "Land: non-priority player -> rejected"
    (isError (perform fixture (.playLand .p2 ⟨1⟩) 10) .wrongPlayer)
  let upkeep := { fixture with turn := { fixture.turn with step := .upkeep } }
  assertTrue "Land: outside main phase -> rejected"
    (isError (perform upkeep (.playLand .p1 ⟨1⟩) 10) .illegalLand)
  let land ← act fixture (.playLand .p1 ⟨1⟩)
  assertTrue "Land: legal action -> fresh battlefield object, no stack, one land used"
    (decide (idsIn land.state .battlefield = [20, 4, 5, 6] ∧ land.state.stack = [] ∧
      land.state.turn.landPlayed = true ∧ land.state.cursor = .priority .p1 false))
  assertTrue "Land: second land in same turn -> rejected"
    (isError (perform land.state (.playLand .p1 ⟨13⟩) 10) .illegalLand)
  let mana ← act land.state (.activateMana .p1 ⟨20⟩)
  assertTrue "Mana ability: controlled untapped land -> tap and add immediately"
    (decide (mana.state.tapped = [⟨20⟩] ∧ mana.state.mana.p1 = blackCost ∧
      mana.state.stack = [] ∧ mana.state.cursor = .priority .p1 false))
  assertTrue "Mana ability: already tapped -> rejected"
    (isError (perform mana.state (.activateMana .p1 ⟨20⟩) 10) .illegalMana)
  assertTrue "Mana ability: opponent's land -> rejected"
    (isError (perform mana.state (.activateMana .p1 ⟨6⟩) 10) .illegalMana)

private def prepareLoss : IO RunResult := do
  let requested ← act fixture (.requestCast .p1 ⟨2⟩)
  assertTrue "Cast negotiation: pending choice does not move or spend the card"
    (decide (requested.status = .choiceRequired ∧ requested.state.stack = [] ∧
      requested.state.game = fixture.game ∧ requested.state.cursor = .chooseCast .p1 ⟨2⟩ false))
  assertTrue "Cast negotiation: pass during choice -> rejected"
    (isError (perform requested.state (.pass .p2) 10) .wrongCursor)
  assertTrue "Cast negotiation: another player cannot commit choice"
    (isError (perform requested.state (.commitCast .p2 (some .p1) lossPayment) 10) .wrongPlayer)
  assertTrue "Cast choice: opponent-only target rejects controller"
    (isError (perform requested.state (.commitCast .p1 (some .p1) lossPayment) 10) .illegalTarget)
  assertTrue "Cast choice: unpayable cost rejected without consuming the spell"
    (isError (perform requested.state (.commitCast .p1 (some .p2) lossPayment) 10) .illegalPayment)
  let black ← act requested.state (.activateMana .p1 ⟨4⟩)
  let colorless ← act black.state (.activateMana .p1 ⟨5⟩)
  assertTrue "Mana during cast choice: remains pending, no stack entry"
    (decide (colorless.state.cursor = .chooseCast .p1 ⟨2⟩ false ∧
      colorless.state.mana.p1 = lossPayment ∧ colorless.state.stack = []))
  assertTrue "Cast choice: paying only colored mana omits generic requirement"
    (isError (perform colorless.state (.commitCast .p1 (some .p2) blackCost) 10) .illegalPayment)
  let cast ← act colorless.state (.commitCast .p1 (some .p2) lossPayment)
  assertTrue "Cast: exact colored + generic payment -> spend mana, new stack ID, retained priority"
    (decide (cast.state.mana.p1 = ManaPool.empty ∧
      cast.state.stack = [⟨⟨20⟩, some .p2⟩] ∧ idsIn cast.state .stack = [20] ∧
      cast.state.game.findObject ⟨2⟩ = none ∧ cast.state.cursor = .priority .p1 false))
  assertTrue "Cast: stale source ID -> rejected"
    (isError (perform cast.state (.requestCast .p1 ⟨2⟩) 10) .objectNotFound)
  assertTrue "Cast: sorcery while stack nonempty -> rejected"
    (isError (perform cast.state (.requestCast .p1 ⟨3⟩) 10) .illegalCast)
  return cast

private def testResponseAndResume : IO Unit := do
  let cast ← prepareLoss
  let opponent ← act cast.state (.pass .p1)
  assertTrue "Opponent: holds priority after first pass"
    (decide (opponent.state.cursor = .priority .p2 true))
  assertTrue "Opponent: sorcery on another player's turn -> rejected"
    (isError (perform opponent.state (.requestCast .p2 ⟨12⟩) 10) .illegalCast)
  let mana ← act opponent.state (.activateMana .p2 ⟨6⟩)
  assertTrue "Intervening mana ability: resets consecutive passes"
    (decide (mana.state.cursor = .priority .p2 false))
  let responseChoice ← act mana.state (.requestCast .p2 ⟨7⟩)
  let response ← act responseChoice.state (.commitCast .p2 (some .p2) whiteCost)
  assertTrue "Instant response: newer spell on top of stack"
    (decide (idsIn response.state .stack = [21, 20] ∧ response.state.cursor = .priority .p2 false))
  let firstPass ← act response.state (.pass .p2)
  let interrupted ← act firstPass.state (.pass .p1) 0
  assertTrue "Second pass with zero fuel: resolve cursor suspended, no effects yet"
    (decide (interrupted.status = .suspended ∧ interrupted.state.cursor = .resolveTop ∧
      interrupted.state.game.life = ⟨20, 20⟩))
  let resolution ← resume interrupted.state 1
  assertTrue "Resolution: only top spell resolves, SBA still pending"
    (decide (idsIn resolution.state .stack = [20] ∧
      idsIn resolution.state (.graveyard .p2) = [22] ∧ resolution.state.game.life = ⟨20, 23⟩ ∧
      resolution.state.cursor = .checkSba .p1 false ∧ resolution.status = .suspended))
  let afterSba ← resume resolution.state 1
  assertTrue "After response: active player gets priority, remaining spell not auto-resolved"
    (decide (afterSba.state.cursor = .priority .p1 false ∧ idsIn afterSba.state .stack = [20]))
  let uninterrupted ← act firstPass.state (.pass .p1)
  assertTrue "Resumption: concatenated trace and snapshot equal uninterrupted execution"
    (decide (uninterrupted.state = afterSba.state ∧
      uninterrupted.events = interrupted.events ++ resolution.events ++ afterSba.events))
  let final ← passPair afterSba.state .p1
  assertTrue "Original spell: resolves separately; empty stack alone doesn't end main phase"
    (decide (final.state.game.life = ⟨20, 19⟩ ∧ final.state.stack = [] ∧
      idsIn final.state (.graveyard .p1) = [23] ∧ final.state.turn.step = .precombatMain ∧
      final.state.cursor = .priority .p1 false))

private def testCancelChoice : IO Unit := do
  let opponent ← act fixture (.pass .p1)
  let choice ← act opponent.state (.requestCast .p2 ⟨7⟩)
  let canceled ← act choice.state (.cancelCast .p2)
  assertTrue "Cancel untouched proposal: restores previous pass state"
    (decide (canceled.state.cursor = .priority .p2 true ∧ canceled.state.game = fixture.game))
  let withMana ← act choice.state (.activateMana .p2 ⟨6⟩)
  let canceledWithMana ← act withMana.state (.cancelCast .p2)
  assertTrue "Cancel after mana action: retains spent tap/mana and resets passes"
    (decide (canceledWithMana.state.cursor = .priority .p2 false ∧
      canceledWithMana.state.tapped = [⟨6⟩] ∧ canceledWithMana.state.mana.p2 = whiteCost))

private def castZero (state : PlayState) (source : ObjectId) (target : Option PlayerId) :
    IO RunResult := do
  let choice ← act state (.requestCast .p1 source)
  act choice.state (.commitCast .p1 target ManaPool.empty)

private def testSbaOrdering : IO Unit := do
  let low := { fixture with game := { fixture.game with life := ⟨3, 20⟩ } }
  let recovery ← castZero low ⟨3⟩ none
  let recovered ← passPair recovery.state .p1
  assertTrue "Whole spell: life briefly below zero then restored before SBA"
    (decide (recovered.state.game.life = ⟨4, 20⟩ ∧ recovered.state.cursor = .priority .p1 false))
  assertTrue "Whole spell: both effects then zone move then SBA then priority"
    (match recovered.events with
      | [.priorityPassed .p2, .lifeChanged .p1 (.loseLife 4),
          .lifeChanged .p1 (.gainLife 5), .spellResolved _, .sbaChecked none,
          .priorityGranted .p1 false] => true
      | _ => false)
  let bothLow := { fixture with game := { fixture.game with life := ⟨3, 3⟩ } }
  let mutualCast ← castZero bothLow ⟨11⟩ (some .p2)
  let ended ← passPair mutualCast.state .p1
  assertTrue "Simultaneous supported SBA losses -> draw, no priority"
    (decide (ended.state.game.life = ⟨0, 0⟩ ∧ ended.state.cursor = .gameOver .draw ∧
      ended.status = .gameOver))
  assertTrue "Terminal state rejects further priority actions"
    (isError (perform ended.state (.pass .p1) 10) .wrongCursor)

def runStackTests : IO Unit := do
  testLandAndMana
  testResponseAndResume
  testCancelChoice
  testSbaOrdering
  IO.println "Passed M2 land, mana, cast choices, LIFO response, resumability and SBA regressions."

end Mtg.Tests.M2
