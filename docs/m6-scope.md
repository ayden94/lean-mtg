# M6: Versioned card corpus and coverage

## Target and snapshot

The target is ordinary Comprehensive Rules card identities associated with paper
Legacy, not every printing or every format. Select the English representative
records in Scryfall's **Oracle Cards** bulk feed with `paper` in `games` and
`legal`, `banned`, or `restricted` in `legalities.legacy`; identify each by
`oracle_id`. A banned card is an in-scope rules target, not a legal deck choice.
Digital-only, nontraditional, and other format-only objects outside this
selection are not part of the denominator. An ordinary card that does meet the
selection is not excluded just because it is difficult or unimplemented.

The M6 inventory is pinned to the Oracle Cards export dated
**2026-12-11 22:01 UTC**, with the CR revision in
[rules-baseline.md](rules-baseline.md). The local compressed JSONL exports used
for the inventory and ruling lookup had these SHA-256 digests:

| Local input | Compressed JSONL SHA-256 |
| --- | --- |
| Oracle Cards | `b00ad92da4b00fe5480af2406b263d98c866bef76c9cb97c872f61ae23af5f5b` |
| Rulings | `e766dfdb6de76c359f463fedf6a12c10d3dd82140c2004528a11b6ea05c60049` |

These are fingerprints of the locally retained bytes, not upstream checksums or
permanent download URLs. The snapshot yielded 39,412 Oracle records; 31,543
unique identities met the filter (31,398 legal and 145 banned). This is an
inventory count, not the count of playable, tested, or proven cards.

## Distribution boundary

Consult the [Scryfall bulk-data documentation](https://scryfall.com/docs/api/bulk-data),
[Wizards Terms](https://company.wizards.com/en/legal/terms), and
[Fan Content Policy](https://company.wizards.com/en/legal/fancontent). Access to
a bulk feed does not establish rights to redistribute all its fields. The
repository distributes original implementation, original test scenarios and
paraphrased observations, stable reference identifiers, and aggregate metadata.
It does not distribute the bulk exports, Oracle text, rulings dumps, artwork,
or a repackaged third-party card dataset. Bulk inputs for a local inventory
remain outside the checkout; public CI does not require them. No permission for
broader redistribution is asserted.

## Coverage boundary

Distinguish a supported ability implementation, a partially modeled card, an
in-scope card with no checked implementation, and an identity outside the
selected inventory. Absence of an implementation is never an empty card or a
successful no-op. An identity whose inventory membership is not known cannot
be labeled out of scope on the strength of a missing implementation alone.
Report rule clauses, theorem statements and checked cross-card interactions
separately; none can be inferred from the number of inventory rows.

| Coverage dimension | Evidence at `oracle-2026-12-11-m6.1` |
| --- | --- |
| Card identities | 5 executable basic-land profiles, 2 registered but non-executable profiles, 31,536 with unclassified abilities. |
| Registered abilities | 5 intrinsic mana profiles and 3 explicitly unsupported catalog bindings. The rest have no ability denominator yet. |
| Rule coverage | CR 305.6 and 605 (basic-land mana); 602.2, 614 and 704 (sampled cost/replacement/SBA behavior); 510.4 (sampled first-strike scheduling). See the [rule baseline](rules-baseline.md) for narrower engine contracts. |
| Proof coverage | No theorem of Oracle fidelity or cross-engine equivalence. Existing theorem scopes do not grow when a catalog profile is registered. In particular, v5 loop proofs still apply to the v4 replay model, and the v6 payment theorem is only a necessary condition on exact payment. |
| Interaction coverage | Two first-strike combat roles and two Druid activation outcomes compared in [validation](m6-validation.md); this is not an interaction denominator. |

The unsupported remainder is part of the target, not removed from it. Specific
gaps in the checked ruling cases include a counter-placement prohibition such
as Solemnity, simultaneous entering objects, and damage-derived counter
replacement (wither/infect). They are not treated as no-ops or substituted
with the zero-counter cost case. Full card execution, legality and arbitrary
cross-card interactions are not inferred from these checks.
