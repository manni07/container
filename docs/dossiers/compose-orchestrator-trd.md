# Technical Requirement Dossier — Compose Orchestrator

## Concrete targets

- `ContainerCompose`: `Yams` DTO decoding, supported-field validation,
  normalized model, project naming, labels, command plans, JSON state, and
  Docker-export rendering.
- `compose`: executable target with `config`, `up`, `ps`, `logs`, `stop`,
  `down`, and `export-docker` subcommands.
- `Sources/Plugins/Compose/config.toml`: CLI plugin metadata.
- `Makefile`: stage, install, and sign the plugin as a built-in plugin.
- `Tests/ContainerComposeTests`: pure intent/safety tests.

## File and data contracts

`state.json` contains `schemaVersion`, project, source digest, normalized
non-secret service metadata, and native identifiers. `manifest.json` contains
export schema version, Compose digest, image references/archive checksum, and
explicit `volumeData: excluded` entries. All destructive selection requires the
three compose labels from the specification.

## Docker contract

Exported `compose.yaml` is a Docker Compose document generated solely from the
normalized subset. The archive is produced with native `container image save`.
README instructions require `docker image load`, `docker compose config`, and
`docker compose up --pull never`. Docker validation is deferred until an
explicit Docker-runtime approval; it is not simulated.

## Rollback

Remove the plugin package/binary and use `container compose down` first for
labelled test resources. The feature alters no daemon protocol or core runtime
data model. Export artifacts are new paths and are never overwritten.

## CIIT adapter boundary

CIIT does not use `container compose up`. The fixed CIIT mapping is implemented
in the two scripts specified by `docs/spec/ciit-native-migration.md`: it loads
digest-verified OCI archives, uses a labelled network and named volumes, and
rolls back only manifest-listed resources after exact label verification.
