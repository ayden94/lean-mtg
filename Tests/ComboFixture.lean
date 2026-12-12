import Mtg

namespace Mtg.Tests.M3
open Mtg.Combo
open Mtg.Play (ManaPool)

def instruction (effect : Effect) : Instruction := { effect }

def permanent (id : Nat) (owner : PlayerId) (profile : Profile) : GameObject :=
  ⟨⟨id⟩, {
    id := ⟨100 + id⟩
    definitionId := profile.definitionId
    owner
    characteristics := {
      name := profile.definitionId
      cardTypes := profile.kinds.map PermanentKind.label
      toughness := profile.baseToughness } }, .battlefield, some owner, []⟩

def scenario (catalog : List Profile) (objects : List GameObject)
    (active : PlayerId := .p1) : State :=
  { game := ⟨⟨20, 20⟩, 20, objects⟩
    active
    step := .precombatMain
    cursor := .priority active false
    nextCardId := 200
    catalog }

def basalt : Profile := {
  definitionId := "Basalt Monolith"
  kinds := [.artifact]
  activated := [
    { effects := [instruction (.addMana .controller .colorless 3)], cost := { tap := true } },
    { effects := [instruction (.untap .source)], cost := { mana := ⟨3, .empty⟩ } }] }

def reflection : Profile := {
  definitionId := "Mana Reflection"
  kinds := [.enchantment]
  replacements := [.increaseTappedMana 1] }

def cleansingSeal : Profile := {
  definitionId := "Seal of Cleansing"
  kinds := [.enchantment]
  activated := [{ effects := [instruction (.destroy .target)]
                  cost := { sacrifice := true }
                  target := .permanent [.artifact, .enchantment] }] }

def monolith (double : Bool := false) (interrupt : Bool := false) : State :=
  let board := [(.p1, basalt)] ++ (if double then [(.p1, reflection)] else []) ++
    (if interrupt then [(.p2, cleansingSeal)] else [])
  scenario (board.map Prod.snd)
    (board.zipIdx.map fun ((player, profile), i) => permanent (i + 1) player profile)

def colorless (amount : Nat) : ManaPool := { colorless := amount }

def monolithSegment : List Action :=
  [.activate .p1 ⟨1⟩ 0 none .empty, .activate .p1 ⟨1⟩ 1 none (colorless 3),
    .pass .p1, .pass .p2]

def druid : Profile := {
  definitionId := "Devoted Druid"
  kinds := [.creature]
  baseToughness := some 2
  activated := [
    { effects := [instruction (.addMana .controller .green 1)], cost := { tap := true } },
    { effects := [instruction (.untap .source)], cost := { counters := some (.minusOne, 1) } }] }

def vizier : Profile := {
  definitionId := "Vizier of Remedies"
  kinds := [.creature]
  baseToughness := some 1
  replacements := [.fewerCreatureCounters .minusOne 1] }

def druidScenario (withVizier : Bool := false) : State :=
  let profiles := [druid] ++ (if withVizier then [vizier] else [])
  scenario profiles (profiles.zipIdx.map fun (p, i) => permanent (i + 1) .p1 p)

def druidSegment : List Action :=
  [.activate .p1 ⟨1⟩ 0 none .empty, .activate .p1 ⟨1⟩ 1 none .empty, .pass .p1, .pass .p2]

def doll (chosen : PlayerId := .p1) : Profile := {
  definitionId := "Stuffy Doll"
  kinds := [.artifact, .creature]
  baseToughness := some 1
  indestructible := true
  activated := [{
    effects := [instruction (.damage (.permanent .source) 1)], cost := { tap := true } }]
  triggered := [{ event := .damageToSource
                  effects := [instruction (.repeatDamage (.player (.fixed chosen)))] }] }

def pariah : Profile := {
  definitionId := "Pariah"
  kinds := [.enchantment]
  enchanted := some ⟨1⟩
  replacements := [.redirectControllerDamageToEnchanted] }

def dollScenario : State :=
  scenario [doll, pariah] [permanent 1 .p1 doll, permanent 2 .p1 pariah]

def dollStart : List Action := [.activate .p1 ⟨1⟩ 0 none .empty, .pass .p1, .pass .p2]
def dollSegment : List Action := [.pass .p1, .pass .p2]

end Mtg.Tests.M3
