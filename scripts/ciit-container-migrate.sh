#! /bin/bash -f
# Copyright © 2026 Apple Inc. and the container project authors.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#   https://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# The generic Compose plugin intentionally does not implement lifecycle
# reconciliation. This adapter maps the reviewed CIIT topology to native
# container commands. It never starts or stops Docker Desktop.

set -euo pipefail
IFS=$'\n\t'
umask 077

readonly script_name="${0##*/}"
readonly default_project_root="/Volumes/ExtremePro/projects/ciit/i2vm-demonstrator"
readonly default_runtime_root="/Volumes/ExtremeSSD/container/runtime-20260724-vmnet"
readonly managed_label="com.apple.container.ciit.managed"
readonly migration_label="com.apple.container.ciit.migration"
readonly installed_container_bin="/Users/turgay/Library/Application Support/com.apple.container-install-20260724/bin/container"

project_root="$default_project_root"
runtime_root="$default_runtime_root"
container_bin="container"
[[ -x "$installed_container_bin" ]] && container_bin="$installed_container_bin"
docker_bin="docker"
skopeo_policy=""
mode="plan"
apply=false
from_docker=false
seed=false
migration_id=""
seed_confirmation=""
bundle=""
env_file=""
source_manifest=""
declare -a oci_archives=()
declare -a expected_archive_hashes=()
declare -a archive_loaded_references=()
declare -a archive_image_references=()

usage() {
    cat <<'EOF'
Usage:
  ciit-container-migrate.sh [plan] [options]
  ciit-container-migrate.sh stage-images --from-docker --apply [options]
  ciit-container-migrate.sh apply --oci-archive FILE [--oci-archive FILE ...] --apply [options]

Options:
  --project-root PATH       CIIT checkout
  --runtime-root PATH       external Container app root
  --bundle PATH             new external migration bundle
  --env-file PATH           CIIT environment file (default: PROJECT/.env)
  --oci-archive FILE        OCI archive to load; repeat for more archives
  --expected-archive-sha256 FILE=SHA256
                            immutable digest for a supplied OCI archive
  --oci-loaded-reference FILE=REF
                            image reference created by loading FILE
  --oci-image-reference FILE=REF
                            CIIT image reference to use after loading FILE
  --source-manifest PATH    owner-only images-staged manifest to consume
  --container-bin PATH      native container CLI (required only for apply)
  --docker-bin PATH         Docker CLI (required only for stage-images)
  --skopeo-policy PATH      policy file for the local Docker-to-OCI transfer
  --from-docker             convert an already-running Docker daemon with skopeo
  --migration-id ID         lowercase DNS-safe resource suffix
  --seed-from-cypher        explicitly seed a freshly created Neo4j volume
  --confirm-seed ID         must match --migration-id when seeding
  --apply                   perform the requested mutating operation

Docker is never launched, stopped, pulled from, saved from, or pruned.
EOF
}

die() { echo "$script_name: $*" >&2; exit 1; }
require_command() { command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"; }
resolve_executable() {
    local candidate="$1"
    if [[ "$candidate" == */* ]]; then
        [[ -f "$candidate" && -x "$candidate" ]] || die "executable is unavailable: $candidate"
        printf '%s' "$candidate"
    else
        command -v "$candidate" 2>/dev/null || die "required command not found: $candidate"
    fi
}
require_external_path() { [[ "$1" == /Volumes/ExtremeSSD/* ]] || die "path must remain on /Volumes/ExtremeSSD: $1"; }
require_id() { [[ "$1" =~ ^[a-z0-9][a-z0-9-]{7,62}$ ]] || die "migration id must be lowercase DNS-safe and at least 8 characters"; }
sha256() { shasum -a 256 "$1" | awk '{print $1}'; }
native() { "$container_bin" "$@"; }
skopeo_command() {
    if [[ -n "$skopeo_policy" ]]; then
        skopeo --policy "$skopeo_policy" "$@"
    else
        skopeo "$@"
    fi
}
new_id() { LC_ALL=C od -An -N6 -tx1 /dev/urandom | tr -d ' \n'; }

expected_hash_for() {
    local archive="$1" item path hash
    for item in "${expected_archive_hashes[@]}"; do
        path="${item%%=*}"
        hash="${item#*=}"
        [[ "$path" == "$archive" ]] && { printf '%s' "$hash"; return 0; }
    done
    return 1
}

pair_value_for() {
    local archive="$1"
    shift
    local item path value
    for item in "$@"; do
        path="${item%%=*}"
        value="${item#*=}"
        [[ "$path" == "$archive" ]] && { printf '%s' "$value"; return 0; }
    done
    return 1
}

archive_json() {
    local archive expected actual source_reference image_reference entry
    local entries=()
    for archive in "${oci_archives[@]}"; do
        expected="$(expected_hash_for "$archive" || true)"
        actual="$(sha256 "$archive")"
        source_reference="$(pair_value_for "$archive" "${archive_loaded_references[@]}" || true)"
        image_reference="$(pair_value_for "$archive" "${archive_image_references[@]}" || true)"
        entry="$(jq -cn --arg path "$archive" --arg sha256 "$actual" --arg expected "$expected" --arg source "$source_reference" --arg image "$image_reference" \
            '{path: $path, sha256: $sha256} + if $expected == "" then {} else {expectedSHA256: $expected} end + if $source == "" then {} else {sourceReference: $source} end + if $image == "" then {} else {imageReference: $image} end')"
        entries+=("$entry")
    done
    printf '%s\n' "${entries[@]:-}" | sed '/^$/d' | jq -s .
}

read_source_manifest() {
    local archive expected source_reference image_reference
    [[ -f "$source_manifest" && ! -L "$source_manifest" ]] || die "source manifest must be a regular file"
    require_external_path "$source_manifest"
    [[ "$(stat -f '%Su:%OLp' "$source_manifest")" == "$(id -un):600" ]] || die "source manifest must be owner-only (0600)"
    jq -e '.schema == "ciit-native-migration/v1" and .status == "images-staged" and (.ociArchives | type == "array" and length > 0)' "$source_manifest" >/dev/null || die "invalid images-staged source manifest"
    while IFS=$'\t' read -r archive expected source_reference image_reference; do
        [[ -n "$archive" && "$expected" =~ ^[a-fA-F0-9]{64}$ && -n "$source_reference" && -n "$image_reference" ]] || die "source manifest has an invalid OCI archive entry"
        oci_archives+=("$archive")
        expected_archive_hashes+=("$archive=$expected")
        archive_loaded_references+=("$archive=$source_reference")
        archive_image_references+=("$archive=$image_reference")
    done < <(jq -r '.ociArchives[] | [.path, .sha256, .sourceReference, .imageReference] | @tsv' "$source_manifest")
}

labels() {
    printf '%s\n' --label "$managed_label=true" --label "$migration_label=$migration_id"
}

record_manifest() {
    local status="$1"
    local temp="$bundle/.manifest.json.$$"
    local archives_json
    archives_json="$(archive_json)"
    jq -n \
        --arg schema "ciit-native-migration/v1" \
        --arg id "$migration_id" \
        --arg status "$status" \
        --arg project_root "$project_root" \
        --arg runtime_root "$runtime_root" \
        --arg env_digest "$(sha256 "$env_file")" \
        --arg compose_digest "$(sha256 "$project_root/docker-compose.yml")" \
        --arg network "ciit-$migration_id" \
        --argjson archives "$archives_json" \
        --argjson containers "$(jq -cn --arg id "$migration_id" '["neo4j", "rabbitmq", "prosody", "backend", "agents", "frontend"] | map("ciit-" + . + "-" + $id)')" \
        --argjson volumes "$(jq -cn --arg id "$migration_id" '["neo4j-data", "neo4j-logs", "prosody-data", "models"] | map("ciit-" + . + "-" + $id)')" \
        '{schema: $schema, migrationId: $id, status: $status, projectRoot: $project_root, runtimeRoot: $runtime_root,
          source: {composeSHA256: $compose_digest, envSHA256: $env_digest}, network: $network,
          containers: $containers, volumes: $volumes, ociArchives: $archives,
          labels: {"com.apple.container.ciit.managed": "true", "com.apple.container.ciit.migration": $id},
          data: {neo4j: "fresh-volume", snapshots: "not-yet-supported"}}' >"$temp"
    chmod 600 "$temp"
    mv "$temp" "$bundle/manifest.json"
}

env_value() {
    local key="$1"
    local value
    value="$(awk -F= -v key="$key" '$0 !~ /^[[:space:]]*#/ && $1 == key {sub(/^[^=]*=/, ""); print; exit}' "$env_file")"
    [[ -n "$value" ]] || die "missing $key in $env_file"
    printf '%s' "$value"
}

write_service_env_files() {
    local neo4j_user neo4j_password rabbitmq_user rabbitmq_password
    neo4j_user="$(env_value NEO4J_USER)"
    neo4j_password="$(env_value NEO4J_PASSWORD)"
    rabbitmq_user="$(env_value RABBITMQ_USER)"
    rabbitmq_password="$(env_value RABBITMQ_PASSWORD)"
    {
        printf 'NEO4J_USER=%s\n' "$neo4j_user"
        printf 'NEO4J_PASSWORD=%s\n' "$neo4j_password"
        printf 'NEO4J_AUTH=%s/%s\n' "$neo4j_user" "$neo4j_password"
        printf 'NEO4J_PLUGINS=["apoc", "n10s"]\n'
        printf 'NEO4J_dbms_security_procedures_unrestricted=apoc.*,n10s.*\n'
        printf 'NEO4J_dbms_security_procedures_allowlist=apoc.*,n10s.*\n'
    } >"$bundle/neo4j.env"
    {
        printf 'RABBITMQ_DEFAULT_USER=%s\n' "$rabbitmq_user"
        printf 'RABBITMQ_DEFAULT_PASS=%s\n' "$rabbitmq_password"
    } >"$bundle/rabbitmq.env"
    chmod 600 "$bundle/neo4j.env" "$bundle/rabbitmq.env"
}

load_archives() {
    ((${#oci_archives[@]} > 0)) || die "apply requires --oci-archive; registry pull is deliberately not inferred"
    local archive expected actual source_reference image_reference
    for archive in "${oci_archives[@]}"; do
        [[ -f "$archive" ]] || die "OCI archive does not exist: $archive"
        [[ ! -L "$archive" ]] || die "OCI archive symlinks are refused: $archive"
        require_external_path "$archive"
        expected="$(expected_hash_for "$archive" || true)"
        source_reference="$(pair_value_for "$archive" "${archive_loaded_references[@]}" || true)"
        image_reference="$(pair_value_for "$archive" "${archive_image_references[@]}" || true)"
        [[ "$expected" =~ ^[a-fA-F0-9]{64}$ ]] || die "OCI archive requires --expected-archive-sha256 $archive=SHA256"
        [[ "$source_reference" =~ ^[A-Za-z0-9._/:@-]+$ ]] || die "OCI archive requires --oci-loaded-reference $archive=REF"
        [[ "$image_reference" =~ ^[A-Za-z0-9._/:@-]+$ ]] || die "OCI archive requires --oci-image-reference $archive=REF"
        actual="$(sha256 "$archive")"
        [[ "$actual" == "$expected" ]] || die "OCI archive digest mismatch: $archive"
        native image load --input "$archive"
        native image tag "$source_reference" "$image_reference"
    done
}

create_resources() {
    local args=()
    while IFS= read -r line; do args+=("$line"); done < <(labels)
    native network create "${args[@]}" "ciit-$migration_id"
    native volume create "${args[@]}" "ciit-neo4j-data-$migration_id"
    native volume create "${args[@]}" "ciit-neo4j-logs-$migration_id"
    native volume create "${args[@]}" "ciit-prosody-data-$migration_id"
    native volume create "${args[@]}" "ciit-models-$migration_id"
}

run_foundation_services() {
    local args=() network="ciit-$migration_id"
    while IFS= read -r line; do args+=("$line"); done < <(labels)
    native run -d --name "ciit-neo4j-$migration_id" --network "$network" "${args[@]}" \
        --publish "127.0.0.1:7474:7474" --publish "127.0.0.1:7687:7687" \
        --mount "type=volume,source=ciit-neo4j-data-$migration_id,target=/data" \
        --mount "type=volume,source=ciit-neo4j-logs-$migration_id,target=/logs" \
        --env-file "$bundle/neo4j.env" neo4j:5.26-community
    native run -d --name "ciit-rabbitmq-$migration_id" --network "$network" "${args[@]}" \
        --publish "127.0.0.1:5672:5672" --publish "127.0.0.1:15672:15672" \
        --env-file "$bundle/rabbitmq.env" rabbitmq:3.12-management
    native run -d --name "ciit-prosody-$migration_id" --network "$network" "${args[@]}" \
        --publish "127.0.0.1:5222:5222" \
        --mount "type=volume,source=ciit-prosody-data-$migration_id,target=/var/lib/prosody" \
        i2vm-demonstrator-prosody
}

wait_for_foundation_health() {
    local neo4j="ciit-neo4j-$migration_id" rabbitmq="ciit-rabbitmq-$migration_id"
    local attempt
    for attempt in {1..30}; do
        if native exec --env-file "$bundle/neo4j.env" "$neo4j" sh -c 'cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" "RETURN 1"' >/dev/null 2>&1; then break; fi
        sleep 2
    done
    native exec --env-file "$bundle/neo4j.env" "$neo4j" sh -c 'cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" "RETURN 1"' >/dev/null
    native exec "$rabbitmq" rabbitmq-diagnostics check_running >/dev/null
}

run_backend() {
    local args=() network="ciit-$migration_id"
    while IFS= read -r line; do args+=("$line"); done < <(labels)
    native run -d --name "ciit-backend-$migration_id" --network "$network" "${args[@]}" \
        --publish "127.0.0.1:8000:8000" \
        --env-file "$env_file" --mount "type=volume,source=ciit-models-$migration_id,target=/app/models" \
        i2vm-demonstrator-backend
}

wait_for_backend_health() {
    local backend="ciit-backend-$migration_id"
    native exec "$backend" python -c 'import socket; [socket.gethostbyname(name) for name in ("neo4j", "rabbitmq", "prosody")]'
    native exec "$backend" python -c 'import urllib.request; urllib.request.urlopen("http://127.0.0.1:8000/api/v1/health", timeout=5).read()' >/dev/null
}

run_dependents() {
    local args=() network="ciit-$migration_id"
    while IFS= read -r line; do args+=("$line"); done < <(labels)
    native run -d --name "ciit-agents-$migration_id" --network "$network" "${args[@]}" \
        --env-file "$env_file" --mount "type=volume,source=ciit-models-$migration_id,target=/app/models" \
        i2vm-demonstrator-agents
    native run -d --name "ciit-frontend-$migration_id" --network "$network" "${args[@]}" \
        --publish "127.0.0.1:3000:80" i2vm-demonstrator-frontend
}

seed_neo4j() {
    $seed || return 0
    [[ "$seed_confirmation" == "$migration_id" ]] || die "--seed-from-cypher requires --confirm-seed $migration_id"
    native exec --env-file "$env_file" "ciit-backend-$migration_id" \
        env PYTHONUNBUFFERED=1 PYTHONPATH=/app I2VM_BASE_DIR=/app python /app/scripts/reseed_neo4j_from_cypher.py
    native exec --env-file "$bundle/neo4j.env" "ciit-neo4j-$migration_id" sh -c \
        'cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" "MATCH (n) RETURN count(n) >= 633 AS nodes_ok"'
    native exec --env-file "$bundle/neo4j.env" "ciit-neo4j-$migration_id" sh -c \
        'cypher-shell -u "$NEO4J_USER" -p "$NEO4J_PASSWORD" "MATCH (n:Configuration) RETURN count(n) >= 500 AS configurations_ok"'
}

stage_from_docker() {
    "$docker_bin" info >/dev/null 2>&1 || die "Docker is not running; start it only after explicit approval"
    require_command skopeo
    mkdir "$bundle/oci"
    local image archive safe
    for image in i2vm-demonstrator-backend:latest i2vm-demonstrator-agents:latest i2vm-demonstrator-frontend:latest neo4j:5.26-community i2vm-demonstrator-prosody:latest rabbitmq:3.12-management; do
        safe="${image//[^a-zA-Z0-9]/_}"
        archive="$bundle/oci/$safe.oci"
        skopeo_command inspect --override-arch arm64 "docker-daemon:$image" >/dev/null
        skopeo_command copy --override-arch arm64 "docker-daemon:$image" "oci-archive:$archive:$safe"
        oci_archives+=("$archive")
        expected_archive_hashes+=("$archive=$(sha256 "$archive")")
        archive_loaded_references+=("$archive=$safe")
        archive_image_references+=("$archive=$image")
    done
    record_manifest "images-staged"
}

while (($#)); do
    case "$1" in
        plan|stage-images|apply) mode="$1" ;;
        --project-root) shift; project_root="${1:-}" ;;
        --runtime-root) shift; runtime_root="${1:-}" ;;
        --bundle) shift; bundle="${1:-}" ;;
        --env-file) shift; env_file="${1:-}" ;;
        --oci-archive) shift; oci_archives+=("${1:-}") ;;
        --expected-archive-sha256) shift; expected_archive_hashes+=("${1:-}") ;;
        --oci-loaded-reference) shift; archive_loaded_references+=("${1:-}") ;;
        --oci-image-reference) shift; archive_image_references+=("${1:-}") ;;
        --source-manifest) shift; source_manifest="${1:-}" ;;
        --container-bin) shift; container_bin="${1:-}" ;;
        --docker-bin) shift; docker_bin="${1:-}" ;;
        --skopeo-policy) shift; skopeo_policy="${1:-}" ;;
        --from-docker) from_docker=true ;;
        --migration-id) shift; migration_id="${1:-}" ;;
        --seed-from-cypher) seed=true ;;
        --confirm-seed) shift; seed_confirmation="${1:-}" ;;
        --apply) apply=true ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
    shift
done

require_command jq
require_command shasum
[[ -d "$project_root" && -f "$project_root/docker-compose.yml" ]] || die "CIIT project or compose file is missing"
env_file="${env_file:-$project_root/.env}"
[[ -f "$env_file" ]] || die "CIIT environment file is missing: $env_file"
[[ -d "$runtime_root" ]] || die "Container runtime root does not exist: $runtime_root"
require_external_path "$runtime_root"
if [[ -n "$source_manifest" ]]; then
    ((${#oci_archives[@]} == 0 && ${#expected_archive_hashes[@]} == 0 && ${#archive_loaded_references[@]} == 0 && ${#archive_image_references[@]} == 0)) || die "--source-manifest cannot be mixed with explicit OCI archive arguments"
    read_source_manifest
fi
migration_id="${migration_id:-$(new_id)}"
require_id "$migration_id"
bundle="${bundle:-$runtime_root/ciit-migrations/$migration_id}"
require_external_path "$bundle"

if [[ "$mode" == "plan" ]]; then
    cat <<EOF
CIIT native migration plan
  project: $project_root
  runtime: $runtime_root
  bundle:  $bundle
  image source: OCI archives only, or stage-images --from-docker after Docker approval
  services: neo4j -> rabbitmq/prosody -> backend -> agents/frontend
  rollback: scripts/ciit-container-rollback.sh --manifest $bundle/manifest.json --apply
EOF
    exit 0
fi

$apply || die "$mode is mutating; re-run with --apply"
if [[ "$mode" == "stage-images" ]]; then
    $from_docker || die "stage-images requires --from-docker; direct docker save archives are rejected"
    docker_bin="$(resolve_executable "$docker_bin")"
    "$docker_bin" info >/dev/null 2>&1 || die "Docker is not running; start it only after explicit approval"
    require_command skopeo
    if [[ -n "$skopeo_policy" ]]; then
        require_external_path "$skopeo_policy"
        [[ -f "$skopeo_policy" && ! -L "$skopeo_policy" ]] || die "skopeo policy must be a regular file"
    fi
fi
[[ ! -e "$bundle" ]] || die "refusing to overwrite existing migration bundle: $bundle"
mkdir -p "$bundle"
chmod 700 "$bundle"

if [[ "$mode" == "stage-images" ]]; then
    stage_from_docker
    exit 0
fi

container_bin="$(resolve_executable "$container_bin")"
record_manifest "preflight"
load_archives
write_service_env_files
record_manifest "images-loaded"
create_resources
record_manifest "resources-created"
run_foundation_services
record_manifest "foundation-started"
wait_for_foundation_health
run_backend
record_manifest "backend-started"
wait_for_backend_health
seed_neo4j
run_dependents
record_manifest "services-started"
record_manifest "completed"
printf 'CIIT migration completed. Roll back with:\n  %s/ciit-container-rollback.sh --manifest %s/manifest.json --apply\n' "$(cd "$(dirname "$0")" && pwd)" "$bundle"
