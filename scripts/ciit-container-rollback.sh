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

# This rollback is manifest- and label-bound. It deliberately does not control
# Docker Desktop or the container system service.

set -euo pipefail
IFS=$'\n\t'
umask 077

readonly script_name="${0##*/}"
readonly managed_label="com.apple.container.ciit.managed"
readonly migration_label="com.apple.container.ciit.migration"

manifest=""
container_bin="container"
apply=false
purge_data=false
confirmation=""

usage() {
    cat <<'EOF'
Usage: ciit-container-rollback.sh --manifest PATH --apply [--purge-data --confirm MIGRATION-ID]

Default execution prints a plan. With --apply it stops/deletes only the
manifest-listed, matching-labelled containers and network. Volumes are
preserved. Purging data is blocked until a verified snapshot is implemented.

Options:
  --container-bin PATH      native container CLI (required only with --apply)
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

while (($#)); do
    case "$1" in
        --manifest) shift; manifest="${1:-}" ;;
        --apply) apply=true ;;
        --purge-data) purge_data=true ;;
        --confirm) shift; confirmation="${1:-}" ;;
        --container-bin) shift; container_bin="${1:-}" ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
    shift
done

require_command jq
[[ -n "$manifest" && -f "$manifest" ]] || die "a manifest file is required"
[[ "$manifest" == /Volumes/ExtremeSSD/*/manifest.json ]] || die "manifest must be inside /Volumes/ExtremeSSD"
[[ ! -L "$manifest" ]] || die "symlink manifests are refused"
[[ "$(stat -f '%Su:%OLp' "$manifest")" == "$(id -un):600" ]] || die "manifest must be owner-only (0600)"
jq -e '.schema == "ciit-native-migration/v1" and (.migrationId | type == "string") and (.containers | type == "array") and (.volumes | type == "array") and (.network | type == "string")' "$manifest" >/dev/null || die "invalid manifest schema"

migration_id="$(jq -r '.migrationId' "$manifest")"
runtime_root="$(jq -r '.runtimeRoot' "$manifest")"
[[ "$migration_id" =~ ^[a-z0-9][a-z0-9-]{7,62}$ ]] || die "invalid migration id"
[[ "$runtime_root" == /Volumes/ExtremeSSD/* ]] || die "manifest runtime root is not external"
jq -e --arg id "$migration_id" '
    .network == ("ciit-" + $id) and
    .containers == (["neo4j", "rabbitmq", "prosody", "backend", "agents", "frontend"] | map("ciit-" + . + "-" + $id)) and
    .volumes == (["neo4j-data", "neo4j-logs", "prosody-data", "models"] | map("ciit-" + . + "-" + $id)) and
    .labels["com.apple.container.ciit.managed"] == "true" and
    .labels["com.apple.container.ciit.migration"] == $id
' "$manifest" >/dev/null || die "manifest resources do not match the CIIT migration id"

if $purge_data; then
    [[ "$confirmation" == "$migration_id" ]] || die "--purge-data requires --confirm $migration_id"
    [[ "$(jq -r '.data.snapshots' "$manifest")" == "verified" ]] || die "data purge is blocked: no verified volume snapshot is recorded"
fi

if ! $apply; then
    printf 'Rollback plan for migration %s\n' "$migration_id"
    while IFS= read -r name; do
        printf '  stop/delete container: %s\n' "$name"
    done < <(jq -r '.containers[]' "$manifest")
    printf '  delete network: %s\n' "$(jq -r '.network' "$manifest")"
    printf '  preserve volumes: %s\n' "$(jq -r '.volumes | join(", ")' "$manifest")"
    exit 0
fi

container_bin="$(resolve_executable "$container_bin")"

has_matching_labels() {
    local kind="$1" name="$2"
    case "$kind" in
        container) "$container_bin" inspect "$name" ;;
        network) "$container_bin" network inspect "$name" ;;
        volume) "$container_bin" volume inspect "$name" ;;
        *) die "internal error: unsupported resource type $kind" ;;
    esac | jq -e --arg id "$migration_id" \
        '.[0].configuration.labels["com.apple.container.ciit.managed"] == "true" and .[0].configuration.labels["com.apple.container.ciit.migration"] == $id' >/dev/null
}

while IFS= read -r name; do
    has_matching_labels container "$name" || die "refusing to remove container without matching labels: $name"
done < <(jq -r '.containers[]' "$manifest")
network="$(jq -r '.network' "$manifest")"
has_matching_labels network "$network" || die "refusing to remove network without matching labels: $network"

while IFS= read -r name; do
    "$container_bin" stop "$name" || true
    "$container_bin" delete "$name"
done < <(jq -r '.containers[] | reverse' "$manifest")
"$container_bin" network delete "$network"

if $purge_data; then
    while IFS= read -r name; do
        has_matching_labels volume "$name" || die "refusing to remove volume without matching labels: $name"
        "$container_bin" volume delete "$name"
    done < <(jq -r '.volumes[]' "$manifest")
fi

jq --arg status "rolled-back" '.status = $status' "$manifest" >"$manifest.tmp"
chmod 600 "$manifest.tmp"
mv "$manifest.tmp" "$manifest"
if $purge_data; then
    volume_preserved="no"
else
    volume_preserved="yes"
fi
printf 'CIIT migration %s rolled back; volumes preserved: %s\n' "$migration_id" "$volume_preserved"
