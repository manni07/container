# Implementation Dossier — Compose Orchestrator

1. Add a library/executable/plugin package with the repository license header.
2. Decode a restricted DTO with Yams; reject unknown/unsafe fields and make
   redacted normalized configuration deterministic.
3. Render an atomic Docker export without copying secret values or volume data.
4. Package the binary in `libexec/container/plugins/compose` and codesign it.
5. Add focused Swift Testing tests for parsing, validation, names, redaction,
   command-array construction, export YAML/manifest, output safety, and plugin
   packaging.
6. Only after passing pure tests, assess native lifecycle/DNS with isolated
   resources. Do not make multi-service claims if alias resolution fails.

7. Keep CIIT as two shell adapters with fixed argument arrays, explicit OCI
   archive digests, owner-only manifests, and label-bound rollback; do not add
   CIIT-specific branches to the generic Compose plugin.

The direct API mapper is intentionally deferred: an argv runner avoids copying
the core CLI's image/kernel/configuration logic. Every invocation is a fixed
executable plus `[String]` arguments; no shell parser is permitted.
