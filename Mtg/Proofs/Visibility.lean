import Mtg.Model.Visibility

namespace Mtg

theorem GameState.viewFor_visibleOnly (state : GameState) (viewer : PlayerId)
    {visible : VisibleObject} (present : visible ∈ (state.viewFor viewer).visibleObjects) :
    visible.zone.isVisibleTo viewer = true := by
  obtain ⟨object, member, equal⟩ := List.mem_map.mp present
  rw [← equal]
  exact (List.mem_filter.mp member).2

end Mtg
