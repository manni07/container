# Session Transfer Protocol — Compose Orchestrator v000

## Purpose

This hand-off records the exact state of the Compose-orchestrator increment so
the next contributor can resume without treating design intent as runtime
evidence.

## Delivered increment

- `ContainerCompose` provides a strict, deterministic Compose subset parser
  and normalizer backed by Yams.
- The `compose` plugin exposes `config` and `export-docker`; it rejects unknown
  or unsafe fields before any native command is run.
- `export-docker` stages a new, owner-only output directory and calls native
  `container image save --output <archive> <images...>` with an argument array.
  It produces `compose.yaml`, `images/images.tar`, `manifest.json`,
  `SHA256SUMS`, and a Docker hand-off README.
- Secrets are omitted from normalized output and export artifacts. Named-volume
  data is deliberately excluded and `--include-volumes` is not available.

## Verified evidence

`swift test --filter ComposeProjectTests` completed with **11 passing focused
tests**. The tests cover the documented rejection and model safety boundary;
they do not prove plugin discovery, image export, or Docker import.

`make check` could not complete because `hawkeye` is unavailable for
non-interactive installation. Record this as an environment/tooling blocker,
not a formatting success.

## Runtime and migration status

The native APIServer was attempted, but VMNet returned status **1001**. Do not
claim DNS aliases, native networking, port exposure, volume persistence, or the
CurveX pilot. Docker remains stopped. No Docker command was run, so the OCI
archive has not been accepted by `docker image load`, and offline
`docker compose ... up --pull never` remains a release gate.

`up`, `ps`, `logs`, `stop`, and `down` intentionally fail with an unavailable
message. Their labelled lifecycle contract and the required DNS proof remain
unimplemented.

## Safe next actions

1. Resolve VMNet status 1001 without rebooting or restarting a computer/server
   unless the operator explicitly approves it.
2. Run the isolated native DNS, port, labelled-cleanup, and volume-persistence
   gates in `docs/tests/compose-orchestrator-test-dossier.md`.
3. Implement only the lifecycle executor justified by those results; preserve
   exact project labels and never use a static-IP or hosts-file fallback.
4. With separate approval to start Docker, export to external storage and run
   `docker image load -i images/images.tar`, `docker compose -f compose.yaml
   config`, and `docker compose -f compose.yaml up -d --pull never`.
5. Add the missing export/path/packaging tests listed in the open-item report,
   then rerun `make test` and `make check` once Hawkeye is available.
6. Configure a secret signing key for `manni07 <abend_schnack@yahoo.de>` for
future commits. This increment has an explicit operator-approved unsigned
   exception because no local secret key is available.

## Git handoff

Feature branch: `agent-workflow/20260724-compose-orchestrator`.
Draft review: [manni07/container#1](https://github.com/manni07/container/pull/1).
The commit is intentionally unsigned under the explicit operator exception;
future commits should return to the repository signing policy once a key exists.

## Constraints to preserve

- Do not overwrite export directories or copy `.env` files.
- Treat named-volume data as non-portable until a separately tested exporter
  exists.
- Keep Docker stopped unless its use is explicitly approved.
- Preserve existing unrelated worktree changes; do not reset, stash, or revert.
