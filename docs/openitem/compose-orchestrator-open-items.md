# Compose Orchestrator — Open Items

This review compares the current implementation with the Compose specification,
architecture/implementation dossiers, and test dossier. Focused pure tests
passed: `swift test --filter ComposeProjectTests` reported 11 passing tests.
The native APIServer starts, but VMNet fails with status 1001; Docker remains
stopped. Those runtime gates therefore have no success claim.

## High

1. **Implement the lifecycle contract before calling this an orchestrator.**
   `Sources/Plugins/Compose/main.swift` deliberately rejects `up`, `ps`,
   `logs`, `stop`, and `down`, while the specification requires their labelled,
   safe lifecycle behaviour and the CurveX pilot. Next command: after VMNet is
   healthy, run the isolated lifecycle and DNS gate from the test dossier;
   implement only the native argv executor justified by that result.
2. **Resolve the VMNet status-1001 gate before multi-service or CurveX work.**
   The specification prohibits static IP or hosts-file fallbacks, and no native
   DNS alias, port, volume-persistence, or CurveX `/health` test can run until
   the network service works. Next command: `container --debug system start`
   followed by the isolated DNS proof command recorded in the test dossier;
   retain the exact VMNet diagnostic if it fails.
3. **Prove Docker image compatibility, not merely artifact generation.**
   `export-docker` invokes `container image save`, but neither `docker image
   load` nor offline `docker compose ... up --pull never` has been run. The
   specification makes this a release gate. Next command: obtain confirmation
   to start Docker, then run those two commands against an external-SSD export
   and record the resulting image IDs and checksums.

## Medium

1. **Make the declared v0.1 model consistent with the implemented one.**
   The specification lists `build.context`, `build.dockerfile`, and
   `build.args` as supported; `ComposeDocumentLoader` rejects every `build`
   field. Bind mounts are also documented as supported but rejected. Next
   command: decide whether to implement each mapping with focused tests or
   revise the supported-model table and acceptance criteria to match this
   export-only increment.
2. **Finish real filesystem confinement for `env_file`.**
   The loader only rejects absolute and lexical `..` paths; it neither resolves
   files relative to the Compose file nor detects missing files and symlink
   escapes. That falls short of the stated path-confinement guarantee. Next
   command: add a project-root-aware path resolver plus missing-file, symlink,
   device, and FIFO rejection tests before any executor reads an env file.
3. **Add the missing export and packaging tests from the test dossier.**
   The 11 passing pure tests do not exercise existing-output refusal, atomic
   staging cleanup, symlink output targets, `SHA256SUMS` verification, the
   argv passed to `image save`, or Makefile-staged plugin discovery. Next
   command: add fixture-based tests with `fake-container.sh`, then run
   `make test` and `make check`.

## Low

1. **Make `config` a genuinely normalized redacted document.**
   It currently prints one line per service with only image and environment
   keys, although the normalizer owns ports, volumes, networks, dependencies,
   profiles, and labels. Next command: define a stable redacted YAML or JSON
   output fixture and add an exact-output test.
2. **Record package installation and precedence evidence.**
   The Makefile stages the plugin, but no automated check verifies that a
   packaged `container compose --help` resolves the bundled plugin and that a
   user override follows the documented precedence. Next command: add a
   packaging smoke test or release checklist command using a staged install.
3. **Expose a machine-readable export schema reference.**
   `manifest.json` has a schema version but no documented field contract or
   upgrade policy, making future Docker-import tooling harder to validate.
   Next command: add a concise manifest schema table and compatibility policy
   beside the Docker migration section of the specification.
