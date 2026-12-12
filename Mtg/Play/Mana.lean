import Mtg.Life

namespace Mtg.Play

inductive ManaKind where
  | white | blue | black | red | green | colorless
deriving DecidableEq, Repr

structure ManaPool where
  white : Nat := 0
  blue : Nat := 0
  black : Nat := 0
  red : Nat := 0
  green : Nat := 0
  colorless : Nat := 0
deriving DecidableEq, Repr

def ManaPool.empty : ManaPool := {}

def ManaPool.total (pool : ManaPool) : Nat :=
  pool.white + pool.blue + pool.black + pool.red + pool.green + pool.colorless

def ManaPool.add (pool : ManaPool) (amount : Nat) : ManaKind → ManaPool
  | .white => { pool with white := pool.white + amount }
  | .blue => { pool with blue := pool.blue + amount }
  | .black => { pool with black := pool.black + amount }
  | .red => { pool with red := pool.red + amount }
  | .green => { pool with green := pool.green + amount }
  | .colorless => { pool with colorless := pool.colorless + amount }

def ManaPool.addOne (pool : ManaPool) (kind : ManaKind) : ManaPool :=
  pool.add 1 kind

def ManaPool.Within (needed available : ManaPool) : Prop :=
  needed.white ≤ available.white ∧ needed.blue ≤ available.blue ∧
  needed.black ≤ available.black ∧ needed.red ≤ available.red ∧
  needed.green ≤ available.green ∧ needed.colorless ≤ available.colorless

instance (needed available : ManaPool) : Decidable (needed.Within available) := by
  unfold ManaPool.Within
  infer_instance

def ManaPool.subtract (pool payment : ManaPool) : ManaPool :=
  ⟨pool.white - payment.white, pool.blue - payment.blue, pool.black - payment.black,
    pool.red - payment.red, pool.green - payment.green, pool.colorless - payment.colorless⟩

structure ManaCost where
  generic : Nat
  required : ManaPool
deriving DecidableEq, Repr

/-- Exact colored/colorless and generic payment, no hybrid/X/alternate costs.
The caller must explicitly specify which mana is spent on the generic part. -/
def ManaCost.Accepts (cost : ManaCost) (pool payment : ManaPool) : Prop :=
  cost.required.Within payment ∧ payment.Within pool ∧
    payment.total = cost.required.total + cost.generic

instance (cost : ManaCost) (pool payment : ManaPool) :
    Decidable (cost.Accepts pool payment) := by
  unfold ManaCost.Accepts
  infer_instance

structure PlayerMana where
  p1 : ManaPool := ManaPool.empty
  p2 : ManaPool := ManaPool.empty
deriving DecidableEq, Repr

def PlayerMana.empty : PlayerMana := {}

def PlayerMana.get (mana : PlayerMana) : PlayerId → ManaPool
  | .p1 => mana.p1
  | .p2 => mana.p2

def PlayerMana.set (mana : PlayerMana) (player : PlayerId) (pool : ManaPool) : PlayerMana :=
  match player with
  | .p1 => { mana with p1 := pool }
  | .p2 => { mana with p2 := pool }

end Mtg.Play
