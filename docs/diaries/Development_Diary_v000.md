# Development Diary v000 — Compose Orchestrator

## Scope

Implemented the first safe, export-oriented increment of the proposed
`container compose` plugin. The work deliberately stops short of claiming a
working Compose runtime.

## Decisions

- A standalone `ContainerCompose` target owns parsing, validation,
  normalization, Docker-export rendering, and manifest generation. The plugin
  remains a thin CLI boundary.
- The accepted Compose model is fail-closed. Unsafe or unsupported input is
  rejected rather than approximated.
- Docker migration is configuration-and-images only in this increment. The
  exporter does not call Docker and does not include environment values or
  named-volume data.
- Native image export uses a direct `Process` argument list, never a shell.

## What was verified

Focused model tests passed: `swift test --filter ComposeProjectTests` reported
11 tests passing. This establishes only the pure validation/normalization
boundary exercised by those tests.

## What was not verified

The VMNet 1001 prerequisite was subsequently repaired by running the executable
from local Application Support while retaining the external data root. This is
network-runtime evidence, not a CIIT deployment result. Docker was kept
stopped; no CIIT image staging, `docker image load`, or offline Docker Compose
round-trip was performed. `make check` remains incomplete because Hawkeye is
not installed non-interactively.

## CIIT adapter increment

Added a separately specified CIIT native migration/rollback pair. It translates
the known six-service Compose topology to labelled native resources, requires
explicit SHA-256-pinned OCI archives, creates only fresh persistent volumes,
and gates destructive Neo4j reseeding behind a matching confirmation. The
rollback is dry-run by default and keeps all volumes unless a future verified
snapshot makes a separate purge possible. Script tests verify checksum refusal,
manifest redaction and permissions, and rollback guards; no live CIIT runtime
claim is made.

The full `make test` gate now passes: 576 tests in 71 suites. TerminalProgress
used `ByteCountFormatter`, whose labels changed with the runner locale. Its
size formatter now owns stable English binary-unit labels and has a focused
regression test. `make check` also passes after the repository-pinned Hawkeye
v6.5.1 installation; the check exposed and corrected five nonconforming
Compose license headers.

With explicit Docker approval, the six already-present CIIT images were staged
as OCI archives in the new external bundle
`/Volumes/ExtremeSSD/container/runtime-20260724-vmnet/ciit-migrations/ciit-stage-20260724-v3`.
The owner-only `images-staged` manifest records all six SHA-256 values; each
archive was recomputed and matched. The staging script now uses explicit
`:latest` tags for locally built CIIT images and accepts an explicit external
`skopeo` policy for a source-only local Docker transfer. Native image loading
and CIIT service startup remain deliberately unperformed pending separate
approval.

The CIIT increment is commit `5f70ad9` (`Add CIIT native migration scripts`)
on the existing review branch. It is intentionally unsigned under the explicit
operator exception.

The required signed commit was attempted with `git commit -S` and correctly
refused: the configured identity `manni07 <abend_schnack@yahoo.de>` has no
local secret GPG key. The operator then explicitly approved an unsigned commit
for this change; GitHub push remains authenticated through the configured HTTPS
remote. The resulting commit is `a58f345` (`Add Compose plugin foundation`)
and the draft review is [PR #1](https://github.com/manni07/container/pull/1).

## Lessons carried forward

1. “OCI export created” is not evidence that Docker can load it. Keep the
   explicit Docker load/config/offline-up gate.
2. A lifecycle command without service-name DNS and exact labels is unsafe.
   Continue to reject lifecycle subcommands until both are demonstrated.
3. Do not silently turn a data migration into a configuration migration.
   The manifest's `volumeData: excluded` declaration is intentional.
4. Documentation must distinguish pure-test success from runtime success;
   this boundary is essential for the CurveX pilot.
