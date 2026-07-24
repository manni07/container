# Compose Orchestrator CLI Plugin Specification

## Status and scope

Proposed for this fork. `container compose` is a CLI-only plugin that translates
a deliberately small Compose subset to the native `container` CLI. It does not
add an XPC daemon, Docker Engine API compatibility, a Docker socket mount, or
full Compose support. Unsupported input fails before it mutates resources.

The fork stays rebasing-friendly: the executable is separately packaged as a
plugin and calls only the sibling native `container` command with an argument
array. It never invokes `docker`, a shell, or Docker Desktop. The pure parser,
validator, planner, state model, and Docker exporter live in `ContainerCompose`
so a direct API executor can replace the command runner later without changing
the Compose contract.

## Commands

```text
container compose -f compose.yaml config
container compose -f compose.yaml up [-d] [--recreate] [SERVICE...]
container compose -f compose.yaml ps [SERVICE...]
container compose -f compose.yaml logs [-f] [SERVICE...]
container compose -f compose.yaml stop [SERVICE...]
container compose -f compose.yaml down [--volumes]
container compose -f compose.yaml export-docker --output ./docker-export [SERVICE...]
```

The default project name is the Compose-file directory name; `--project-name`
overrides it. Project and service names use a narrow DNS-safe identifier
grammar. `up` creates `<project>-<service>` containers and stamps every
container, network, and named volume with:

```text
com.apple.container.compose.project=<project>
com.apple.container.compose.service=<service>
com.apple.container.compose.managed=true
```

`down` enumerates resources first and removes only resources with the exact
project and managed labels. It never prunes, removes external resources, or
acts on an inferred name alone.

## Plugin installation

The packaged fork plugin is installed at:

```text
libexec/container/plugins/compose/
  config.toml
  bin/compose
```

An administrator may install an overriding user plugin at
`libexec/container-plugins/compose/`; that directory has precedence in
`PluginLoader`. Neither layout contains a `services` section in `config.toml`.

## Supported v0.1 model

| Compose element | Behaviour |
| --- | --- |
| `services.*.image` | Native image pull/run. |
| `build.context`, `build.dockerfile`, `build.args` | Native build with a project-local context. |
| `command`, `entrypoint`, `working_dir` | Native process arguments. |
| `environment`, `env_file` | Explicit key/value data only; redact values in output/state. |
| `ports` | Native publish mapping. |
| named `volumes`, bind mounts | Native volume/mount mapping; socket mounts rejected. |
| `networks` | Project-scoped native networks. |
| short/long `depends_on`, `profiles` | Deterministic dependency selection; health condition only after proof. |
| `labels` | Preserved except reserved `com.apple.container.compose.*` keys. |

The following are v0.1 errors: `privileged`, devices/capabilities, Docker
socket mounts, `deploy`, `extends`, `include`, secrets/configs, host networking,
restart policies, external networks/volumes, arbitrary YAML tags/anchors/merge
keys, unresolved inherited host variables, and any unknown field. `config` and
`up` show the service and field path plus remediation.

## Safety and state

Validation happens before images, networks, volumes, containers, or state are
created. Compose, `env_file`, build-context, and bind paths are resolved from
the Compose file parent; escapes, symlink escapes, devices/FIFOs, and external
binds are rejected by default. `--allow-external-binds` is a future explicit
opt-in, not implicit compatibility behaviour.

State is JSON under `<app-root>/compose/<project>/state.json`, obtained from
`ClientHealthCheck.ping()`. It contains normalized non-secret definitions,
resource IDs, source/config digests, image references, and deployment status.
It is reconciliation metadata, never authority over labelled live resources.
State and generated artifacts use owner-only permissions. No environment value
or registry credential is written to state, plans, logs, or diagnostics.

`up` is idempotent. A digest or normalized-definition change reports drift
unless `--recreate` is supplied. Failure leaves known partial resources intact
and reports them; the operator chooses the explicit recovery command.

## DNS and lifecycle gate

Multi-service support is blocked on a native proof that a `client` on a project
network can resolve and connect to `database` by service name, and that the
mapping disappears after the target is deleted. Static-IP or hosts-file
fallbacks are prohibited. Until the proof passes, only dependency-free pilot
services are supported and `depends_on` fails loudly.

## Reversible Docker migration

`export-docker` is a read-only, atomic artifact generator; it does not start,
stop, install, or communicate with Docker. It writes to a new target directory
(or requires explicit future `--force` handling), stages in an owner-only
temporary sibling, rejects symlink targets, and renames only after checksums
verify.

```text
docker-export/
  compose.yaml       # Docker Compose YAML from the normalized supported model
  images/images.tar  # OCI-compatible archive made by `container image save`
  manifest.json      # schema version, resource/image mapping, SHA-256 values
  SHA256SUMS
  README.md          # exact Docker load/config/up instructions
```

Generated Compose YAML preserves supported service names, images, build
metadata, ports, networks, dependencies, and named-volume declarations. It
omits tool-owned labels and secret values; it retains a safe project-local
`env_file` reference only when the user separately supplies that file on the
Docker host. It never copies `.env` files. Bind mounts, external resources, and
unsupported features are errors, not silent rewrites.

Image archives must be tested with `docker image load -i images/images.tar`
before claiming a Docker round trip. The README then requires
`docker compose -f compose.yaml config` and `up -d --pull never`, so a test
cannot pass by downloading an image.

Named-volume *data* is explicitly **not** portable in v0.1: there is no native
volume-export API. The manifest declares `volumeData: "excluded"`; an
`--include-volumes` request fails loudly. A later design may add a quiesced,
allowlisted helper-image archive API with path validation, content digests, and
tested Docker restore instructions. This limitation prevents false claims of
data migration.

## CurveX pilot and acceptance

The first pilot is the dependency-free CurveX `market-ingestion` service. It
must build/run on the external Apple runtime, answer `/health`, retain its
named-volume data across restart, and leave unrelated resources untouched on
`down`. Its Docker export must produce checksummed artifacts. A real Docker
load/`docker compose config`/`up --pull never` test is a separate approval and
release gate; it must not use the local system disk for image pulls.

The `curvex-dev` trio and full stack remain deferred until DNS aliases,
health-gated dependencies, and the Docker-socket-free Local Control redesign
are proven.

## Verification requirements

- Unit tests cover YAML rejection, path confinement, interpolation/redaction,
  normalization, labels, dependency ordering, drift, export manifest, and
  checksum reproducibility.
- Integration tests cover plugin discovery, native port/volume lifecycle, safe
  `down`, and the DNS Phase-0 proof.
- Docker round-trip tests verify `docker load`, offline Compose config/up, and
  secret/bind/volume-data limits only when Docker operation is explicitly
  approved.
- `make test`, affected integration tests, `make check`, and a signed commit
  are required before the feature is reported ready.

## CIIT exception adapter

CIIT is not evidence that the generic lifecycle contract is implemented. Its
reviewed six-service topology is translated by the separate, manifest-bound
scripts specified in [CIIT Native Container Migration](ciit-native-migration.md).
They use only the native CLI, fresh labelled volumes, OCI archive checksums,
and a fail-closed rollback path. Docker remains an explicitly approved source
of images, never a runtime dependency of the adapter.
