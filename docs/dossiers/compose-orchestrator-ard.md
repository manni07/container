# Architecture Requirement Dossier — Compose Orchestrator

## Outcome

Add `container compose` as a separately packageable CLI plugin that safely
orchestrates a narrow Compose subset and produces a reversible Docker export.

## Architecture decision

`ContainerCompose` is a pure library target for parsing, validation, planning,
state, and export. The `compose` executable is a thin ArgumentParser front end
installed as a CLI plugin. Its v0.1 executor uses only an argv-based sibling
`container` command runner—never a shell or Docker—so it inherits the native
CLI's creation semantics without broad refactoring. A future direct
`ContainerAPIClient` executor remains a replacement behind the same plan API.

## Boundaries

- Input: project-local Compose YAML and explicit environment data.
- Authority: labelled native resources; state only records reconciliation data.
- Output: native resource commands or a checked Docker-export directory.
- Excluded: Docker socket/API, host-service management, unbounded Compose
  compatibility, and v0.1 volume-data export.

## Mandatory gates

1. Validate all input before mutation.
2. Prove native DNS service aliases before multi-service lifecycle support.
3. Prove `container image save` archive acceptance by Docker before claiming a
   full image round trip.
4. Never call Docker or copy secrets during export.
5. Remove only fully labelled project resources.

CIIT is a separate fixed-topology adapter, not a relaxation of these generic
Compose gates. Its narrower architecture and rollback contract are specified
in `docs/spec/ciit-native-migration.md`.

## Risks and mitigations

| Risk | Mitigations |
| --- | --- |
| Incorrect native mapping | narrow subset; normalized plan tests; argv array runner |
| Cross-project deletion | exact labels; enumerate before delete; no prune |
| Secret/path exposure | project-root confinement; redaction; owner-only state/artifacts |
| False Docker portability | explicit volume exclusion; checksums; empirical Docker gate |
| DNS incompatibility | Phase-0 test; block dependents; no static-IP fallback |
