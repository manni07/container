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

set -euo pipefail

repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
migrate="$repo_root/scripts/ciit-container-migrate.sh"
rollback="$repo_root/scripts/ciit-container-rollback.sh"
runtime_root="/Volumes/ExtremeSSD/container/runtime-20260724-vmnet"
test_root="$(mktemp -d "$runtime_root/ciit-script-tests.XXXXXX")"
trap '/bin/rm -rf "$test_root"' EXIT

assert_contains() {
    local actual="$1" expected="$2"
    [[ "$actual" == *"$expected"* ]] || {
        echo "expected output to contain: $expected" >&2
        exit 1
    }
}

bash -n "$migrate"
bash -n "$rollback"

plan_bundle="$test_root/plan-bundle"
plan_output="$($migrate plan --bundle "$plan_bundle" --migration-id ciit-test1)"
assert_contains "$plan_output" "CIIT native migration plan"
[[ ! -e "$plan_bundle" ]] || { echo "plan created a bundle" >&2; exit 1; }

fake_docker="$test_root/docker-not-running"
printf '#! /bin/sh\nexit 1\n' >"$fake_docker"
chmod 700 "$fake_docker"
stage_bundle="$test_root/stage-bundle"
if "$migrate" stage-images --from-docker --apply --docker-bin "$fake_docker" --bundle "$stage_bundle" --migration-id ciit-test2 >/dev/null 2>&1; then
    echo "stage-images accepted a stopped Docker daemon" >&2
    exit 1
fi
[[ ! -e "$stage_bundle" ]] || { echo "failed Docker preflight created a bundle" >&2; exit 1; }

fake_docker_running="$test_root/docker-running"
printf '#! /bin/sh\n[ "$1" = info ] && exit 0\nexit 1\n' >"$fake_docker_running"
chmod 700 "$fake_docker_running"
fake_skopeo="$test_root/skopeo"
skopeo_log="$test_root/skopeo.log"
printf '#! /bin/bash\nprintf "%%s\\n" "$*" >> "%s"\nif [[ "$1" == --policy ]]; then shift 2; fi\nif [[ "$1" == copy ]]; then archive="${@: -1}"; archive="${archive#oci-archive:}"; archive="${archive%%:*}"; printf "fixture OCI archive\\n" >"$archive"; fi\n' "$skopeo_log" >"$fake_skopeo"
chmod 700 "$fake_skopeo"
skopeo_policy="$test_root/skopeo-policy.json"
printf '{"default":[{"type":"insecureAcceptAnything"}]}' >"$skopeo_policy"
chmod 600 "$skopeo_policy"
staged_bundle="$test_root/staged-bundle"
PATH="$test_root:$PATH" "$migrate" stage-images --from-docker --apply --docker-bin "$fake_docker_running" --skopeo-policy "$skopeo_policy" --bundle "$staged_bundle" --migration-id ciit-test6 >/dev/null
jq -e '[.ociArchives[] | .imageReference] == ["i2vm-demonstrator-backend:latest", "i2vm-demonstrator-agents:latest", "i2vm-demonstrator-frontend:latest", "neo4j:5.26-community", "i2vm-demonstrator-prosody:latest", "rabbitmq:3.12-management"]' "$staged_bundle/manifest.json" >/dev/null || {
    echo "stage-images did not retain the exact CIIT image tags" >&2
    exit 1
}
grep -F -- "--policy $skopeo_policy inspect --override-arch arm64 docker-daemon:i2vm-demonstrator-backend:latest" "$skopeo_log" >/dev/null || {
    echo "stage-images did not use the external policy for an explicitly tagged image" >&2
    exit 1
}

fake_container="$test_root/container-should-not-run"
native_log="$test_root/native.log"
printf '#! /bin/sh\nprintf "unexpected native call\\n" >> "%s"\nexit 1\n' "$native_log" >"$fake_container"
chmod 700 "$fake_container"
broken_archive="$test_root/broken.oci"
printf 'not an OCI archive\n' >"$broken_archive"
staging_dir="$test_root/staging-bundle"
mkdir "$staging_dir"
source_manifest="$staging_dir/manifest.json"
printf '{"schema":"ciit-native-migration/v1","status":"images-staged","ociArchives":[{"path":"%s","sha256":"0000000000000000000000000000000000000000000000000000000000000000","sourceReference":"broken","imageReference":"i2vm-demonstrator-backend"}]}\n' "$broken_archive" >"$source_manifest"
chmod 600 "$source_manifest"
apply_bundle="$test_root/apply-bundle"
if "$migrate" apply --apply --bundle "$apply_bundle" --migration-id ciit-test4 --container-bin "$fake_container" --source-manifest "$source_manifest" >/dev/null 2>&1; then
    echo "apply accepted an OCI archive with the wrong checksum" >&2
    exit 1
fi
[[ ! -e "$native_log" ]] || { echo "native CLI ran before archive checksum verification" >&2; exit 1; }
[[ -f "$apply_bundle/manifest.json" ]] || { echo "failed apply did not retain a rollback manifest" >&2; exit 1; }
[[ "$(stat -f '%OLp' "$apply_bundle/manifest.json")" == "600" ]] || { echo "manifest is not owner-only" >&2; exit 1; }
neo4j_secret="$(awk -F= '$1 == "NEO4J_PASSWORD" {sub(/^[^=]*=/, ""); print; exit}' /Volumes/ExtremePro/projects/ciit/i2vm-demonstrator/.env)"
jq -e --arg secret "$neo4j_secret" '[.. | strings | select(. == $secret)] | length == 0' "$apply_bundle/manifest.json" >/dev/null || {
    echo "manifest contains the Neo4j secret" >&2
    exit 1
}

valid_archive="$test_root/valid.oci"
printf 'fixture OCI archive\n' >"$valid_archive"
valid_sha="$(shasum -a 256 "$valid_archive" | awk '{print $1}')"
valid_stage_dir="$test_root/valid-staging-bundle"
mkdir "$valid_stage_dir"
valid_source_manifest="$valid_stage_dir/manifest.json"
printf '{"schema":"ciit-native-migration/v1","status":"images-staged","ociArchives":[{"path":"%s","sha256":"%s","sourceReference":"ciit_backend_archive","imageReference":"i2vm-demonstrator-backend"}]}\n' "$valid_archive" "$valid_sha" >"$valid_source_manifest"
chmod 600 "$valid_source_manifest"
native_calls="$test_root/native-calls.log"
fake_native="$test_root/container-success"
printf '#! /bin/sh\nprintf "%%s\\n" "$*" >> "%s"\n' "$native_calls" >"$fake_native"
chmod 700 "$fake_native"
completed_bundle="$test_root/completed-bundle"
"$migrate" apply --apply --bundle "$completed_bundle" --migration-id ciit-test5 --container-bin "$fake_native" --source-manifest "$valid_source_manifest" >/dev/null
grep -Fx 'image tag ciit_backend_archive i2vm-demonstrator-backend' "$native_calls" >/dev/null || {
    echo "OCI source image was not retagged for CIIT" >&2
    exit 1
}
grep -Fx 'network create --label com.apple.container.ciit.managed=true --label com.apple.container.ciit.migration=ciit-test5 ciit-ciit-test5' "$native_calls" >/dev/null || {
    echo "native network was not created with the migration labels" >&2
    exit 1
}

manifest_dir="$test_root/rollback-bundle"
mkdir "$manifest_dir"
manifest="$manifest_dir/manifest.json"
printf '%s\n' '{"schema":"ciit-native-migration/v1","migrationId":"ciit-test3","runtimeRoot":"/Volumes/ExtremeSSD/container/runtime-test","network":"ciit-ciit-test3","containers":["ciit-neo4j-ciit-test3","ciit-rabbitmq-ciit-test3","ciit-prosody-ciit-test3","ciit-backend-ciit-test3","ciit-agents-ciit-test3","ciit-frontend-ciit-test3"],"volumes":["ciit-neo4j-data-ciit-test3","ciit-neo4j-logs-ciit-test3","ciit-prosody-data-ciit-test3","ciit-models-ciit-test3"],"labels":{"com.apple.container.ciit.managed":"true","com.apple.container.ciit.migration":"ciit-test3"},"data":{"snapshots":"not-yet-supported"}}' >"$manifest"
chmod 600 "$manifest"
rollback_output="$($rollback --manifest "$manifest")"
assert_contains "$rollback_output" "Rollback plan for migration ciit-test3"
if "$rollback" --manifest "$manifest" --purge-data --confirm ciit-test3 >/dev/null 2>&1; then
    echo "rollback accepted purge without a verified snapshot" >&2
    exit 1
fi

echo "CIIT migration script tests passed"
