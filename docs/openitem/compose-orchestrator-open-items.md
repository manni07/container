# Compose Orchestrator — Open Items

The native runtime networking prerequisite is now healthy. The generic Compose
plugin remains deliberately validation/export-only; CIIT is covered by the
separate, narrow adapter in `docs/spec/ciit-native-migration.md`.

## High

1. **Obtain a new approval before starting Docker for CIIT image staging.**
   The external runtime store is empty. The only implemented Docker source is
   `stage-images --from-docker`, which requires Docker to already be running
   and an installed `skopeo`; it never starts Docker itself.
2. **Run the approved live CIIT gate.**
   OCI/arm64 loading, native service-name DNS, Neo4j/RabbitMQ health, explicit
   seed counts, and loopback frontend/API checks have not been executed.
3. **Keep generic `container compose up` unavailable.**
   The CIIT mapping is intentionally fixed and reviewed; general lifecycle
   reconciliation still needs its own DNS, failure, and safe-cleanup proof.

## Medium

1. **Design a verified Neo4j logical backup/restore path.**
   The scripts only create fresh native volumes. They must not copy a live
   Docker volume until an offline Neo4j 5.26 dump/restore with checksums is
   specified and tested.
2. **Package or document `skopeo` provenance for the operator.**
   Staging fails closed when it is unavailable; no package is installed by the
   repository scripts.
3. **Add a native runtime integration suite.**
   The checked-in shell tests prove plan, checksum rejection, redaction, and
   rollback guardrails with fakes, not a live CIIT application deployment.

## Low

1. **Add a manifest schema fixture.**
   It would make compatibility changes to `ciit-native-migration/v1` explicit.
2. **Record image digests in a source-controlled release manifest.**
   This would remove manual digest entry when loading OCI archives.
3. **Add optional browser smoke automation.**
   It should remain loopback-only and run only after the live deployment gate.
