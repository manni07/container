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

`make test` rebuilt the complete suite but failed in existing
`TerminalProgressTests`: the test expects the English unit `bytes`, while this
macOS environment renders `Byte`. The focused `ComposeProjectTests` (11) and
`Tests/ScriptTests/ciit-container-scripts.sh` pass. No progress-formatting file
was changed because it is unrelated to the CIIT adapter.

## Runtime and migration status

VMNet status **1001** was repaired by relocating the runtime executable from
the external volume to the local Application Support directory while keeping
the runtime app root, images, data, and network state on the ExtremeSSD. The
native default network now has a verified NAT configuration. Docker remains
stopped. No Docker command has been run, so image staging and Docker round-trip
claims remain release gates.

`up`, `ps`, `logs`, `stop`, and `down` intentionally fail with an unavailable
message. CIIT is instead implemented as a fixed, native-command adapter in
`scripts/ciit-container-migrate.sh`, with the separate rollback script and
specification in `docs/spec/ciit-native-migration.md`. Its live image-load,
DNS, health, seed, and UI gates have not yet been run.

## Safe next actions

1. Obtain separate approval to start Docker, then run the CIIT
   `stage-images --from-docker --apply` flow with installed `skopeo`; retain
   the generated SHA-256 manifest on the ExtremeSSD.
2. After the image gate, run the explicit CIIT apply/health/seed checks from
   `docs/tests/compose-orchestrator-test-dossier.md`.
3. Use the manifest-bound rollback script for any interrupted CIIT migration;
   it preserves data volumes by default.
4. Keep generic Compose lifecycle work separate and only implement it after
   its own isolated DNS, port, labelled-cleanup, and persistence gates.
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
The CIIT migration/rollback increment is commit `5f70ad9` on that branch and
was pushed to the same review.

## Constraints to preserve

- Do not overwrite export directories or copy `.env` files.
- Treat named-volume data as non-portable until a separately tested exporter
  exists.
- Keep Docker stopped unless its use is explicitly approved.
- Preserve existing unrelated worktree changes; do not reset, stash, or revert.
