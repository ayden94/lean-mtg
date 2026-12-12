import Mtg.Loop.Certificate

namespace Mtg.Loop
open Mtg.Combo
open Mtg.Play (Outcome)

structure Budget where
  automatic : Nat
  actions : Nat
  deriving DecidableEq, Repr

inductive Classification where
  | voluntary
  | mandatory
  | bounded
  | notShortcuttable
  | unknown
  | suspended
  deriving DecidableEq, Repr

structure Analysis where
  classification : Classification
  reason : Option Stop := none
  recurrence : Option Recurrence := none
  decisions : List Decision := []
  outcome : Option Outcome := none
  interventionPending : Bool := false
  verifiedRounds : Nat := 0
  rules : List String := []
  deriving DecidableEq, Repr

private def optionalActors (actions : List Action) : List PlayerId :=
  (actions.filterMap fun action =>
    match action with
    | .activate actor .. => some actor
    | _ => none).eraseDups

private def triggerOrigin (frame : Frame) : Bool :=
  match frame.origin with | .triggered .. => true | .activated .. => false

private def involved (events : List Trace) : List ObjectId :=
  (events.flatMap fun trace =>
    match trace with
    | .triggered frame | .resolved frame | .putOnStack frame => [frame.context.source]
    | .replaced rule .. => [rule.source]
    | .committed (.damage source (.permanent victim) _) _ => [source, victim]
    | .committed (.damage source (.player _) _) _ => [source]
    | _ => []).eraseDups

private def cannotActivate (s : State) (id : ObjectId) : Bool :=
  (s.permanent id).any fun (_, p) =>
    p.activated.all fun ability => ability.cost.tap &&
      decide (id ∈ s.tapped ∨ (.creature ∈ p.kinds ∧ id ∈ s.summoningSick))

-- A forcedChain never changes the battlefield, tap status or summoning sickness.
-- Ignore affordability and targets here: the test must not miss an intervention
-- that only becomes legal at a later priority point (e.g. with more mana).
def hasPotentialIntervention (s : State) : Bool :=
  (s.game.objectsIn .battlefield).any fun obj => !cannotActivate s obj.id

private def forcedChain (s : State) (observed : Replay) : Bool :=
  observed.decisions.all (fun d => match d.action with | .pass _ => true | _ => false) &&
  observed.events.any (fun event => match event with | .resolved f => triggerOrigin f | _ => false) &&
  observed.events.all (fun event =>
    match event with
    | .resolved f | .putOnStack f => triggerOrigin f
    | .choice .. | .activated .. | .manaAbility .. | .illegalTarget .. | .stateBased .. => false
    | .committed (.move ..) _ | .committed (.token ..) _ | .committed (.tapped ..) _
    | .committed (.counters ..) _ => false
    | _ => true) &&
  (involved observed.events).all (cannotActivate s)

private def classify (s : State) (segment : List Action) (first : Replay) : Classification :=
  match optionalActors segment with
  | [_] => .voluntary
  | [] => if forcedChain s first then .mandatory else .notShortcuttable
  | _ => .notShortcuttable

private def stopped (reason : Stop) : Analysis :=
  let classification := match reason with
    | .automaticBudget | .actionBudget => Classification.suspended
    | .pendingChoice | .notShortcuttable => Classification.notShortcuttable
    | _ => Classification.unknown
  { classification, reason := some reason }

private def boundedCheck (s : State) (actions : List Action) (budget : Budget) (rounds : Nat) :
    Except Stop State :=
  if !s.valid then .error .invalidInitialState
  else if actions.isEmpty || rounds = 0 then .error .emptySegment
  else if actions.length * rounds > budget.actions then .error .actionBudget
  else repeatState s budget.automatic actions rounds

def analyze (s : State) (actions : List Action) (budget : Budget)
    (bounded : Option Nat := none) : Analysis :=
  if actions.length > budget.actions then stopped .actionBudget
  else match certify s budget.automatic actions with
    | .ok cert =>
      let classification := classify s actions cert.first
      match classification with
      | .mandatory =>
        let pending := hasPotentialIntervention s
        { classification, recurrence := some cert.recurrence, decisions := cert.first.decisions
          interventionPending := pending
          outcome := if pending then none else some .draw
          rules := if pending then ["733.2b", "733.5"] else ["104.4b", "733.4", "733.5"] }
      | .voluntary =>
        { classification, recurrence := some cert.recurrence, decisions := cert.first.decisions
          rules := ["733.1b", "733.2a"] }
      | _ => {
          (stopped .notShortcuttable) with
          recurrence := some cert.recurrence
          decisions := cert.first.decisions }
    | .error .noInvariant =>
      match bounded with
      | none => stopped .noInvariant
      | some rounds =>
        match boundedCheck s actions budget rounds with
        | .ok _ => { classification := .bounded, verifiedRounds := rounds, rules := ["733.2a"] }
        | .error reason => stopped reason
    | .error reason => stopped reason

theorem draw_needs_mandatory_certificate (s : State) (actions : List Action)
    (budget : Budget) (bounded : Option Nat)
    (draw : (analyze s actions budget bounded).outcome = some .draw) :
    ∃ cert : Certificate s budget.automatic actions,
      certify s budget.automatic actions = .ok cert ∧
      classify s actions cert.first = .mandatory ∧ hasPotentialIntervention s = false := by
  unfold analyze at draw
  split at draw
  · simp [stopped] at draw
  · cases h : certify s budget.automatic actions with
    | ok cert =>
      cases status : classify s actions cert.first <;> simp [h, status, stopped] at draw
      cases possible : hasPotentialIntervention s <;> simp [possible] at draw
      exact ⟨cert, rfl, status, rfl⟩
    | error reason =>
      cases reason <;> simp [h, stopped] at draw
      cases bounded <;> simp at draw
      split at draw <;> simp at draw

structure Proposal where
  proposer : PlayerId
  actions : List Action
  rounds : Nat
  deriving DecidableEq, Repr

inductive Response where
  | accept (actor : PlayerId)
  | shorten (actor : PlayerId) (round : Nat) (actionIndex : Nat)
  | declineIntervention (actor : PlayerId) (proposerDeclines : Bool)
  deriving DecidableEq, Repr

inductive Shortcut where
  | taken (state : State) (rounds : Nat)
  | intervene (state : State) (decision : Decision) (completedRounds : Nat) (actionIndex : Nat)
  | mandatoryDraw
  deriving DecidableEq, Repr

private def validProposal (s : State) (proposal : Proposal) (budget : Budget) :
    Except Stop Unit := do
  unless s.valid do throw .invalidInitialState
  unless priorityHolder s.cursor = some proposal.proposer do throw .invalidResponse
  if proposal.actions.isEmpty || proposal.rounds = 0 then throw .emptySegment
  if proposal.actions.length > budget.actions then throw .actionBudget
  if (optionalActors proposal.actions).length > 1 then throw .notShortcuttable

def takeShortcut (s : State) (proposal : Proposal) (response : Response) (budget : Budget) :
    Except Stop Shortcut := do
  validProposal s proposal budget
  let (cert, mandatory) ← match certify s budget.automatic proposal.actions with
    | .ok cert =>
      match classify s proposal.actions cert.first with
      | .voluntary => pure (some cert, false)
      | .mandatory => pure (some cert, true)
      | _ => throw .notShortcuttable
    | .error .noInvariant =>
      let _ ← boundedCheck s proposal.actions budget proposal.rounds
      pure (none, false)
    | .error reason => throw reason
  let unopposed := mandatory && !hasPotentialIntervention s
  let finishRound := fun n =>
    match cert with
    | some evidence => Except.ok (evidence.recurrence.jump s n)
    | none => repeatState s budget.automatic proposal.actions n
  match response with
  | .accept responder =>
    unless responder = proposal.proposer.other do throw .invalidResponse
    if unopposed then return .mandatoryDraw
    else return .taken (← finishRound proposal.rounds) proposal.rounds
  | .declineIntervention responder proposerDeclines =>
    unless responder = proposal.proposer.other ∧ proposerDeclines = true ∧ mandatory = true do
      throw .invalidResponse
    return .mandatoryDraw
  | .shorten responder round index =>
    unless responder = proposal.proposer.other ∧ round < proposal.rounds do throw .invalidResponse
    let some proposed := proposal.actions[index]? | throw .invalidResponse
    let checkpoint ← replayState (← finishRound round) budget.automatic (proposal.actions.take index)
    let (decision, _) ← replayStep checkpoint proposed budget.automatic
    unless decision.actor = responder do throw .invalidResponse
    if unopposed then return .mandatoryDraw
    else return .intervene checkpoint decision round index

def performIntervention (s : State) (proposal : Proposal) (response : Response)
    (different : Action) (budget : Budget) : Except Stop Result := do
  let .intervene state decision .. ← takeShortcut s proposal response budget
    | throw .invalidResponse
  if decision.action = different then throw .invalidResponse
  (act state different budget.automatic).mapError Stop.illegalAction

end Mtg.Loop
