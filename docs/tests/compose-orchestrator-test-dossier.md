# Test Dossier — Compose Orchestrator

## Phase 1: model and safety (focused Swift tests)

1. minimal image service normalizes deterministically;
2. unknown service field reports its path;
3. `privileged` is rejected before planning;
4. reserved labels are rejected;
5. unsafe project/service identifiers are rejected;
6. explicit environment values are redacted;
7. inherited/bare environment entries are rejected;
8. a socket bind is rejected;
9. an `env_file` escape is rejected;
10. a dependency cycle reports all services.

## Phase 2: export and package

1. export YAML preserves image/ports/networks;
2. export omits managed labels;
3. export omits environment values;
4. volume manifest says `excluded`;
5. bind mount export fails;
6. output plan contains no shell string;
7. manifest digest is deterministic;
8. existing output target fails;
9. generated README requires offline Docker startup;
10. Makefile stages config and executable together.

## Phase 3: runtime, when approved

1. plugin discovery; 2. image run; 3. port probe; 4. named-volume persistence;
5. safe down; 6. DNS alias proof; 7. health-gated ordering; 8. partial failure;
9. CurveX health; 10. Docker `load`/`compose config`/offline `up`.

Pass criterion: all selected tests pass. Runtime/Docker tests that lack a
separate approved runtime are documented with exact commands and no success
claim.

## Phase 4: CIIT adapter

1. `Tests/ScriptTests/ciit-container-scripts.sh` checks shell syntax,
   non-mutating planning, stopped-Docker refusal before bundle creation,
   archive checksum rejection before native invocation, owner-only manifest
   permissions, secret redaction, and blocked data purge.
2. With fresh Docker approval, stage each `linux/arm64` Docker image through
   `skopeo` into a new external bundle and retain its SHA-256 manifest.
3. With explicit runtime approval, load the verified archives; prove native DNS
   for Neo4j/RabbitMQ/Prosody, health gates, optional seed counts, loopback UI,
   and manifest-bound rollback with volumes preserved.
