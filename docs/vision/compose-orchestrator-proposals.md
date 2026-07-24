# Proposal Dossier — Compose Orchestrator

## Delta and QWF

| Rank | Proposal | Current state | Target |
| ---: | --- | --- | --- |
| 1 | Label-safe lifecycle | commands unavailable | `up`/`down` proven on isolated resources |
| 2 | Native DNS gate | VMNet blocked | service aliases verified, no static-IP fallback |
| 3 | Docker round trip | archive only | offline Docker import/start proven |
| 4 | Path-safe input | lexical validation | canonical project-root confinement |
| 5 | Volume data migration | explicitly excluded | quiesced, checksummed data transfer |

## 1. Label-safe lifecycle executor

Rationale: make the orchestrator useful without broad Docker emulation.

- Pros: native semantics; isolated cleanup; enables CurveX pilot.
- Cons: native CLI/API coupling; more integration tests; DNS dependency.
- Risks/mitigations: cross-project deletion — exact labels, enumerate/inspect,
  no prune; partial deploy — persisted state, explicit recovery, no rollback by
  default; command drift — argv fixtures, versioned adapter, focused smoke test.

## 2. DNS capability gate

Rationale: service names are Compose's critical multi-service contract.

- Pros: correct dependency behavior; no brittle addresses; clear stop rule.
- Cons: VMNet dependency; may require upstream work; delays full stacks.
- Risks/mitigations: runtime failure — preserve diagnostics, isolate test app
  root, ask before service action; false success — delete/recreate assertion,
  two-network test, port-connect assertion; workaround pressure — prohibit
  hosts/static-IP fallback, document decision, retain a blocked feature flag.

## 3. Offline Docker round trip

Rationale: turn the export promise into measured compatibility.

- Pros: reversible adoption; portable images; objective migration evidence.
- Cons: requires Docker approval; consumes external storage; format variance.
- Risks/mitigations: hidden pull — `--pull never`, offline network check,
  manifest digests; incompatible tar — `docker image load` gate, capture image
  IDs, retain archive; secret leakage — secret scan, no `.env` copy, owner-only
  artifact permissions.

## 4. Canonical path confinement

Rationale: Compose paths are untrusted local input.

- Pros: protects secrets; predictable projects; safer errors.
- Cons: fewer permissive workflows; platform-specific tests; opt-in design.
- Risks/mitigations: symlink escape — standardized URLs, symlink resolution,
  tests; special files — regular-file checks, reject devices/FIFOs, size cap;
  usability regressions — exact remediation, explicit future opt-in, examples.

## 5. Quiesced named-volume exporter

Rationale: configuration-only migration is not application-data migration.

- Pros: complete portability path; checksummed backups; transparent restore.
- Cons: new native API/helper image; downtime requirement; format ownership.
- Risks/mitigations: inconsistent data — require stopped/quiesced services,
  snapshot marker, restore checksum; archive traversal — allowlisted tar
  writer, path validation, extraction test; accidental overwrite — new Docker
  volume only, explicit restore command, never reuse an existing volume.

## Review record

`agy` was attempted twice for the earlier dossiers but returned off-task timeout
help rather than a review. This proposal therefore uses the independent
architecture, security, simulation, unit, E2E, DevOps, and open-item evidence.
