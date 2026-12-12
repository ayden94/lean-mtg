import Mtg.Model.State

namespace Mtg.Mechanics

structure Seat where
  index : Nat
deriving DecidableEq, Repr

structure Seating where
  turnOrder : List Seat
  departed : List Seat := []
deriving DecidableEq, Repr

def Seating.isPresent (seating : Seating) (seat : Seat) : Bool :=
  decide (seat ∈ seating.turnOrder ∧ seat ∉ seating.departed)

def Seating.present (seating : Seating) : List Seat :=
  seating.turnOrder.filter seating.isPresent

def Seating.valid (seating : Seating) : Bool :=
  decide (2 ≤ seating.turnOrder.length ∧ seating.turnOrder.Nodup ∧ seating.departed.Nodup) &&
    seating.departed.all (fun seat => decide (seat ∈ seating.turnOrder))

-- Rotate from the seat even when that seat has left the current game.
def Seating.after (seating : Seating) (seat : Seat) : List Seat :=
  let before := seating.turnOrder.takeWhile (· != seat)
  let after := seating.turnOrder.drop (before.length + 1)
  if seat ∈ seating.turnOrder then (after ++ before).filter seating.isPresent else []

def Seating.apnap (seating : Seating) (active : Seat) : List Seat :=
  (if seating.isPresent active then [active] else []) ++ seating.after active

def Seating.leave (seating : Seating) (seat : Seat) : Option Seating :=
  if seating.isPresent seat then some { seating with departed := seat :: seating.departed }
  else none

inductive MatchOutcome where
  | winner (seat : Seat)
  | draw
deriving DecidableEq, Repr

def Seating.outcome (seating : Seating) : Option MatchOutcome :=
  match seating.present with
  | [] => some .draw
  | [seat] => some (.winner seat)
  | _ => none

structure Priority where
  holder : Seat
  passed : List Seat := []
deriving DecidableEq, Repr

inductive PriorityResult where
  | handOff (priority : Priority)
  | resolveTop
  | endStep
deriving DecidableEq, Repr

private def Priority.next (priority : Priority) (seating : Seating)
    (stackEmpty : Bool) : PriorityResult :=
  if seating.present.all (fun seat => decide (seat ∈ priority.passed)) then
    if stackEmpty then .endStep else .resolveTop
  else match (seating.after priority.holder).head? with
    | some holder => .handOff { priority with holder }
    | none => if stackEmpty then .endStep else .resolveTop

def Priority.pass (priority : Priority) (seating : Seating) (actor : Seat)
    (stackEmpty : Bool) : Option PriorityResult :=
  if actor = priority.holder ∧ seating.isPresent actor then
    let next := { priority with passed := (actor :: priority.passed).eraseDups }
    some (next.next seating stackEmpty)
  else none

def Priority.takeAction (priority : Priority) (seating : Seating) (actor : Seat) : Option Priority :=
  if actor = priority.holder ∧ seating.isPresent actor then some { holder := actor } else none

def Priority.onDeparture (priority : Priority) (seatingAfter : Seating) : Option Priority :=
  if seatingAfter.isPresent priority.holder then some priority
  else (seatingAfter.after priority.holder).head?.map fun holder => { holder }

end Mtg.Mechanics
