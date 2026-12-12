# JSON protocol v6: checked combat scenarios

Version 6 executes a bounded combat scenario on the expanded mechanics
model. It does not replace versions 1–5. In particular, the v5 certificates
describe v4 transitions only and are not valid for v6 replays.

## Replay input

```json
{
  "version": 6,
  "operation": "replayCombat",
  "players": [{"seat":1,"life":20},{"seat":2,"life":20}],
  "active": 1,
  "field": {
    "printed": [
      {"object":1,"controller":1,"keywords":[],"text":[],"characteristics":{
        "name":"Attacker","manaCost":null,"colors":[],"colorIndicator":[],
        "supertypes":[],"cardTypes":["Creature"],"subtypes":[],
        "rulesTextRef":null,"abilityRefs":[],"power":2,"toughness":2,
        "loyalty":null,"defense":null
      }}
    ],
    "status": [],
    "effects": [],
    "faceDown": []
  },
  "nextObjectId": 2,
  "actions": [
    {"declareAttackers":{"actor":1,"attacks":[{"attacker":1,"defender":2}]}},
    {"pass":{"actor":1}},
    {"pass":{"actor":2}},
    {"declareBlockers":{"actor":2,"blocks":[]}},
    {"pass":{"actor":1}},
    {"pass":{"actor":2}},
    {"assignDamage":{"actor":1,"batch":[{"source":1,"victim":{"player":{"seat":2}},"amount":2}]}},
    {"assignDamage":{"actor":2,"batch":[]}}
  ]
}
```

The input battlefield is a trusted scenario recipe, not a deck format or a
claim the board is reachable. The supplied player list is in turn order.
All IDs are nonnegative integers and object IDs are distinct and below
`nextObjectId`. Every replay starts at a declaration and recomputes its
state from the recipe and the actions. The result is a checked prefix:
an input/priority cursor, `done`, or a winner/draw from the modeled
remaining players, with rule-tagged events. To continue, append actions
to the original input; an output snapshot is not an input trust boundary.
The current limits are eight players, 256 starting permanents, 32
continuous effects, and 512 actions.

## Supported combat model

Players are the attack destinations. The engine checks the supported
attack/block keywords; damage uses the current evaluated characteristics,
one assignment per seat in APNAP order, and a single commit before SBAs.
The model retains blocked status after a blocker leaves, supports
first/double strike and trample, resolves lethal damage and lifelink before
continuing, and carries priority around the living roster. If a defender
leaves, remaining damage cannot be assigned to that player. Trigger order
at each priority boundary is explicit when a controller has multiple
queued supported death triggers.

A departing priority holder hands off to the next living seat without
passing. After damage, creature deaths and life-total losses are checked
from the same state; the next check sees all permanents and effects that
left in that round. A terminal game does not run further checks or grant
priority. An empty attack declaration skips blockers and damage. If
creatures attacked but left combat afterward, the later priority
windows remain even when the only legal assignments are empty.

An optional `hands` list defines supported one-target instant scenarios;
optional `mana` lists `{seat, available}` pools available at the first
priority window. Casts choose exactly one alternative or the normal cost,
plus any selected additional costs, and supply an exact payment. A
successful cast gets a new stack object; passing resolves it only if the
creature target remains legal. This currently supports explicit power and
toughness changes; no fee or mana is paid for a rejected cast. Unspent
mana is cleared when leaving a step.

The replay does not cover planeswalker/battle destinations, bands,
general attack/block requirements or costs, damage prevention and
replacement, arbitrary continuous-effect applicability, or a whole game.
The lower-level Lean face module has a separate contract. This endpoint
is not an Oracle text interpreter.

An optional `faces` list adds trusted face definitions with `printed`
(a battlefield object and its orientation) and a nullable `turnUpCost`.
A `turnFaceUp` action requires the current controller's priority and
exact payment, doesn't use the stack, and keeps the object ID. A
typed `transform` instant uses the stack, then changes a transforming
permanent without allocating a new battlefield object. The response
omits hidden definitions and unplayed hand cards; their public
representations or hand counts remain. The input recipe itself is
trusted and must not be exposed to opponents.

See [rules-baseline.md](rules-baseline.md) for versioned ownership and
evidence when assessing individual mechanics.
