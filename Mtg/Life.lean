namespace Mtg

inductive PlayerId where
  | p1
  | p2
deriving DecidableEq, Repr

def PlayerId.other : PlayerId → PlayerId
  | .p1 => .p2
  | .p2 => .p1

structure LifeState where
  playerOneLife : Int
  playerTwoLife : Int
deriving DecidableEq, Repr

def LifeState.life (state : LifeState) : PlayerId → Int
  | .p1 => state.playerOneLife
  | .p2 => state.playerTwoLife

inductive LifeEffect where
  | gainLife (amount : Nat)
  | loseLife (amount : Nat)
deriving DecidableEq, Repr

def LifeEffect.apply (effect : LifeEffect) (life : Int) : Int :=
  match effect with
  | .gainLife amount => life + Int.ofNat amount
  | .loseLife amount => life - Int.ofNat amount

structure CardDefinition where
  id : String
  effect : LifeEffect
deriving DecidableEq, Repr

/-- A single-player life effect in isolation from other rules and abilities.
It does not perform spell resolution or state-based actions. -/
def applyLifeEffect (state : LifeState) (target : PlayerId)
    (effect : LifeEffect) : LifeState :=
  match target with
  | .p1 => { state with playerOneLife := effect.apply state.playerOneLife }
  | .p2 => { state with playerTwoLife := effect.apply state.playerTwoLife }

end Mtg
