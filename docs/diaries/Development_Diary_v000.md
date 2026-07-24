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

The external native runtime could not pass its startup/network gate because
VMNet reported status 1001. Consequently, no DNS alias, lifecycle, port,
volume-persistence, CurveX `/health`, or plugin-installation proof exists.
Docker was kept stopped; no `docker image load` or offline Docker Compose
round-trip was performed. `make check` remains incomplete because Hawkeye is
not installed non-interactively.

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
