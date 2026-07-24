# CIIT Native Container Migration

## Status and decision

This specification adds a CIIT-specific migration adapter. It deliberately does
not implement general `container compose up`: the current Compose plugin is a
safe config/export foundation, while CIIT needs build-image handling, health
gates, persistent data, and native DNS proof that have not yet been proven for
a generic Compose lifecycle.

The adapter is implemented by `scripts/ciit-container-migrate.sh` and
`scripts/ciit-container-rollback.sh`. Both use only the native `container`
CLI. They never start or stop Docker, run a prune command, or delete an
unlabelled resource. The migration script is a plan by default; all mutation
requires `--apply`.

## Inputs and image contract

The CIIT source project defaults to
`/Volumes/ExtremePro/projects/ciit/i2vm-demonstrator`. Images are stored in a
new bundle below the external Container app root, defaulting to
`/Volumes/ExtremeSSD/container/runtime-20260724-vmnet/ciit-migrations/`.
Existing directories are refused.

Supported image sources are pre-existing OCI archives and, only when Docker is
already running, an installed `skopeo` converter. `stage-images --from-docker`
converts each `docker-daemon:` image to an OCI archive on the ExtremeSSD. It
never invokes Docker Desktop, `docker pull`, `docker save`, or `docker compose
up`. Every archive must be checksummed and every image must be `linux/arm64`.
Direct `docker image save` input is rejected because native `container image
load` documents OCI-compatible input only. If `skopeo` has no system policy,
the operator may supply an owner-only, external `--skopeo-policy` file. Such a
policy is limited to the already approved local Docker source; archive SHA-256
verification remains mandatory before native image loading.

The approved two-step transfer is deliberately explicit:

```sh
scripts/ciit-container-migrate.sh stage-images --from-docker --apply \
  --skopeo-policy /Volumes/ExtremeSSD/container/tooling-20260724-skopeo/local-docker-policy.json \
  --migration-id ciit-stage-20260724 --bundle /Volumes/ExtremeSSD/container/runtime-20260724-vmnet/ciit-migrations/ciit-stage-20260724

scripts/ciit-container-migrate.sh apply --apply \
  --migration-id ciit-20260724 --bundle /Volumes/ExtremeSSD/container/runtime-20260724-vmnet/ciit-migrations/ciit-20260724 \
  --source-manifest /Volumes/ExtremeSSD/container/runtime-20260724-vmnet/ciit-migrations/ciit-stage-20260724/manifest.json
```

The first command requires a separately approved, already-running Docker and
`skopeo`; it produces an owner-only `images-staged` manifest. The second
creates a different, new bundle and verifies each staged archive against the
SHA-256 from that manifest before invoking the native CLI. It also retags the
OCI archive's declared source reference to CIIT's required image reference;
OCI archive formats do not guarantee that the Docker tag is retained.
Externally obtained OCI archives use `--oci-archive FILE
--expected-archive-sha256 FILE=SHA256 --oci-loaded-reference FILE=REF
--oci-image-reference FILE=REF`.

## Compose-to-native mapping

| Compose service | Native container | Persistent resources | Start gate |
| --- | --- | --- |
| `neo4j` | `ciit-neo4j-<id>` | `/data`, `/logs` volumes; 7474/7687 loopback | `cypher-shell` |
| `rabbitmq` | `ciit-rabbitmq-<id>` | project network; 5672/15672 loopback | diagnostics check |
| `prosody` | `ciit-prosody-<id>` | `/var/lib/prosody` volume; 5222 loopback | process start |
| `backend` | `ciit-backend-<id>` | models volume; 8000 loopback | DNS plus `/api/v1/health` |
| `agents` | `ciit-agents-<id>` | models volume | backend gate passed |
| `frontend` | `ciit-frontend-<id>` | 3000 loopback | backend gate passed |

The adapter uses immutable image contents rather than CIIT's development bind
mounts. The normal `.env` file is passed by path; generated Neo4j/RabbitMQ env
files are owner-only and never copied into the manifest. Before application, a
backend DNS probe must resolve `neo4j`, `rabbitmq`, and `prosody`; no static IP
or hosts-file workaround is allowed.

## Persistent data and reseeding

Volumes are newly created, labelled, and unique to the migration id. Neo4j
reseeding is never implicit: `apply --seed-from-cypher --confirm-seed <id>` is
required, and it is permitted only against the fresh native volume created by
that invocation. The existing reseed helper deletes all graph nodes; it must
verify at least 633 nodes and 500 `Configuration` nodes after completion.

No live Docker volume is copied. A logical Neo4j restore remains blocked until
an offline Neo4j 5.26 dump/restore has checksum and fresh-volume proof.

## Manifest and rollback

`manifest.json` is written atomically in the external bundle with mode 0600.
It records only redacted source digests, image archive checksums, exact native
resource names, dependency order, status, and a random migration id. Secrets
and `.env` content are excluded.

Rollback accepts only this manifest. It validates its schema, ownership,
external-root confinement, and migration id; then it stops/deletes only the
recorded containers and network after checking the matching management label.
Volumes are preserved. `--purge-data --confirm <migration-id>` is a separate
operation and fails unless a future verified volume snapshot is recorded. The
script never alters Docker assets or stops the container runtime.

## Return path to Docker

The migration is deliberately additive: it never mutates or deletes the
original Docker images, containers, or volumes. Returning the unchanged CIIT
deployment to Docker therefore consists of applying the native rollback
manifest, then—under a separate Docker approval—starting the original Compose
project. The rollback script does not start Docker.

Image portability in the other direction is supported by the native CLI's
`container image save` OCI archive followed by Docker's explicitly approved
`docker image load`; the archive must be checksummed and tested with
`docker compose config` before use. Persistent data is different: Neo4j data
created on the native runtime is **not** copied back automatically. A future
Docker return with changed graph data requires a quiesced Neo4j 5.26 logical
dump, SHA-256 manifest, fresh Docker-volume restore, and node/configuration
count proof. Until that gate exists, native data is preserved by rollback and
the Docker return path is configuration-and-images only.

## Operational gates

`apply` is blocked until an OCI/arm64 image source is present. A real CIIT
deployment additionally requires explicit approval before starting Docker for
the optional transfer, native DNS validation, health checks, data-seed counts,
and browser/API verification. A failed or interrupted operation keeps its
manifest and reports the exact rollback command.
