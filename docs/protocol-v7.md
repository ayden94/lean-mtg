# Protocol v7: checked card lookup

Version 7 is a catalog interface, not a new game engine or a new replay format.
It selects a row in the published, original catalog of
[M6 definitions](m6-scope.md). Versions 1–6 keep their previous contracts.

```json
{"version":7,"operation":"resolveCard","revision":"oracle-2026-12-11-m6.1","oracleId":"b34bb2dc-c1af-4d77-b0b3-a0fb342a5fc6"}
```

This returns `status: "resolveCard"` and `entry`, a v3 catalog entry for the
green basic-land mana profile with `definitionId` equal to the queried ID.
The caller still provides and validates the state and chooses the action in v3.
`operation: "coverage"` requires the same revision and returns the registered
cards with per-ability entries. An `unsupported` implementation includes its
reason; an engine fixture for part of a card is not a complete playable profile.

Errors exit nonzero with `status: "error"` and a stable code:

| Code | Meaning |
| --- | --- |
| `invalid_request` | A required request field is missing or ill-typed, or the operation is unknown. |
| `revision_mismatch` | This build has no catalog at the requested revision. |
| `unknown_identity` | This identity has no registered definition; membership in the private inventory is unknown to the CLI. |
| `unsupported_card` | The catalog has a row, but the card cannot be resolved to a complete executable profile. |

For a **local-only** complete inventory report, use the exact compressed JSONL
input described in [M6 scope](m6-scope.md), and write the output outside the
checkout. From the repository root, once `lake build --wfail` has passed:

```sh
set -o pipefail
printf '%s  %s\n' b00ad92da4b00fe5480af2406b263d98c866bef76c9cb97c872f61ae23af5f5b "$ORACLE_JSONL_GZ" |
  shasum -a 256 -c &&
  gzip -dc "$ORACLE_JSONL_GZ" |
  lake env lean --run tools/OracleInventory.lean > "$PRIVATE_REPORT"
```

Rows outside the selected format filter are omitted. In-scope rows with no
definition have `coverage: "unclassified_abilities"` and `abilities: null`,
not an empty ability list. Registered rows show typed abilities and distinguish
`executable_profile` from `unsupported_profile`. Do not commit local reports.
