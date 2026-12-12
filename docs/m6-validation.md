# M6 ruling and independent-engine validation

## Official ruling fixtures

The source is the Wizards-authored rulings dated December 7, 2018 for
[Devoted Druid](https://gatherer.wizards.com/SHM/en-us/110/devoted-druid)
and the April 18, 2017 rulings for
[Vizier of Remedies](https://gatherer.wizards.com/AKH/en-us/38/vizier-of-remedies),
as identified in the pinned ruling input in [M6 scope](m6-scope.md).
The original Lean fixtures in `Tests/ComboFixture.lean` exercise these shared
mechanisms in v4, not a complete playable definition in v7.

- The untap activation pays the counter cost before the ability resolves. In
  `Tests/Combo.lean`, Druid is still tapped with the ability pending, and its
  counter is already present. On the second activation without Vizier the
  source dies before the untap can act on it.
- A replacement that changes the payable placement to zero does not prevent
  activation. With Vizier the counter total is zero while the untap is pending,
  the ability resolves, and the repeated sequence gains mana.
- A prohibition against placing counters is a different situation. No
  prohibited-cost or arbitrary replacement interaction is claimed by these
  fixtures.

## Independent observations

XMage source: `magefree/mage` at
`275e0a5956ddb59f8431edcd97d7b542ae8f06bc`. The independent fixtures are
upstream tests, not an implementation of our typed recipe. The Lean side
runs in `lake exe mtg-tests` (`Tests/Combat.lean`, `Tests/Combo.lean`).

| XMage test | Compared observation | Lean-only precision |
| --- | --- | --- |
| `FirstStrikeTest#firstStrikeAttacker` | The first-strike attacker survives; the ordinary blocker dies. | No player damage. The typed fixture only models the strike ability, not every ability of the upstream named card. |
| `FirstStrikeTest#firstStrikeBlocker` | The first-strike blocker survives; the ordinary attacker dies. | No player damage. |
| `DevotedDruidTest#test_PutCounter_Normal` | After the activation resolves, the Druid untaps. | One -1/-1 counter was already present before resolution. |
| `DevotedDruidTest#test_PutCounter_ModifiedToZeroCounters` | With Vizier present, activation still resolves and untaps. | Zero counters were placed; repeat yields mana. |

From the root of a clean XMage checkout at that commit, with JDK 17:

```sh
mvn -pl Mage.Tests -am \
  '-Dtest=FirstStrikeTest#firstStrikeAttacker+firstStrikeBlocker,DevotedDruidTest#test_PutCounter_Normal+test_PutCounter_ModifiedToZeroCounters' \
  -Dsurefire.failIfNoSpecifiedTests=false test
```

No disagreement was observed on those four shared outputs. This does not
compare complete states, Oracle coverage, or unselected engine behavior. If a
future result differs, check that the states describe the same scenario and
adjudicate against the pinned CR and official rulings, not whichever engine
has the larger card catalog. Here CR 510.4 settles the strike boundary and the
Druid ruling plus CR 602.2/614 determine when a payable placement may become
zero without invalidating the activation.
