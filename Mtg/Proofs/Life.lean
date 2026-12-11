import Mtg.Life

namespace Mtg

theorem applyLifeEffect_preservesOtherPlayer (state : LifeState) (target : PlayerId)
    (effect : LifeEffect) :
    (applyLifeEffect state target effect).life target.other = state.life target.other := by
  cases target <;> rfl

theorem applyLifeEffect_updatesTarget (state : LifeState) (target : PlayerId)
    (effect : LifeEffect) :
    (applyLifeEffect state target effect).life target = effect.apply (state.life target) := by
  cases target <;> rfl

end Mtg
