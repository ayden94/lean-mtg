import Mtg.Mechanics.Casting
import Mtg.Mechanics.Seats

namespace Mtg.Tests.M5
open Mtg.Mechanics

private def expect (name : String) (holds : Bool) : IO Unit :=
  unless holds do throw (IO.userError name)

def runMechanicInputTests : IO Unit := do
  let costs : CastingCosts := {
    normal := some ⟨5, { blue := 1 }⟩,
    alternatives := [⟨1, ⟨0, {}⟩⟩],
    optionalAdditional := [⟨2, ⟨2, { green := 1 }⟩⟩],
    increases := [⟨1, {}⟩],
    genericReduction := 2 }
  let selection : CostSelection := ⟨some 1, [2]⟩
  let .ok locked := lockCastingCost costs selection
    | throw (IO.userError "Alternative cost and additional mana failed to lock")
  expect "Casting: free alternative with additional mana, increase and reduction -> one green and one generic"
    (decide (locked.mana = ⟨1, { green := 1 }⟩))
  expect "Casting: duplicate additional cost selection -> rejected before payment"
    (match lockCastingCost costs ⟨some 1, [2, 2]⟩ with
     | .error .invalidAdditional => true | _ => false)
  expect "Casting: enough total mana but no required green -> rejected"
    (match locked.pay { colorless := 3 } { colorless := 2 } with
     | .error .illegalPayment => true | _ => false)
  expect "Casting: exact selected payment -> preserve only the unspent mana"
    (match locked.pay { green := 1, colorless := 2 } { green := 1, colorless := 1 } with
     | .ok mana => decide (mana = { colorless := 1 }) | _ => false)

  let p1 : Seat := ⟨1⟩
  let p2 : Seat := ⟨2⟩
  let p3 : Seat := ⟨3⟩
  let seating : Seating := { turnOrder := [p1, p2, p3] }
  let initial : Priority := { holder := p1 }
  let some (.handOff forP2) := initial.pass seating p1 false
    | throw (IO.userError "P1 did not hand off")
  let some (.handOff forP3) := forP2.pass seating p2 false
    | throw (IO.userError "Stack resolved before P3 had priority")
  expect "Priority: all three pass with stack entries -> resolve top"
    (decide (forP3.pass seating p3 false = some .resolveTop))
  let some reduced := seating.leave p2
    | throw (IO.userError "P2 could not leave valid seating")
  expect "Departure: P2 leaves at priority -> P3 receives it, not the stack"
    (decide (forP2.onDeparture reduced false = .handOff ⟨p3, [p1]⟩))
  expect "Departure: absent active-player anchor retains turn order"
    (decide (reduced.apnap p2 = [p3, p1] ∧ reduced.outcome = none))
  IO.println "Passed M5 casting-cost lock, exact payment and multi-seat priority regressions."

end Mtg.Tests.M5
