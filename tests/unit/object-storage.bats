#!/usr/bin/env bats
# The S3 settings, the external provider check (with a fake runtime standing in
# for rclone) and what an external provider changes: dependencies,
# recommendations and placement.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

external_env() {
    write_env 'S3_PROVIDER=external' 'S3_ENDPOINT=https://s3.example.test' 'S3_REGION=eu-1' \
        'S3_URL_STYLE=path' 'S3_ACCESS_KEY_ID=AKIDEXAMPLE' 'S3_SECRET_ACCESS_KEY=topsecret' \
        'S3_BUCKET_LAKEHOUSE=lake' 'S3_BUCKET_MLFLOW=flow' 'S3_BUCKET_LANGFUSE='
}

# A runtime whose rclone fails the calls matching the pattern.
fake_rclone() {
    fake_runtime docker "" "case \"\$*\" in ${1:-__none__}) echo 'AccessDenied' >&2; exit 1 ;; esac"
    write_conf 'RUNTIME="docker"' 'DOCKER_MODE="rootless"'
}

@test "the provider is garage unless .env says otherwise" {
    run lib 's3_provider; stack_external object-storage || echo local'
    assert_success
    assert_output "garage
local"
}

@test "only object storage can be external" {
    write_env 'S3_PROVIDER=external'
    run lib 'external_stacks; stack_external postgres || echo no'
    assert_output "object-storage
no"
}

@test "with garage the settings are written from Garage's key" {
    use_runtime docker rootless
    fake_runtime docker "" 'exit 1'   # no garage container yet
    write_env 'GARAGE_S3_ACCESS_KEY=GKabc' 'GARAGE_S3_SECRET_KEY=s3cr3t' 'S3_ENDPOINT=http://old:1'
    run lib 's3_sync_settings'
    assert_success
    assert_file_contains "$(env_file)" 'S3_PROVIDER=garage'
    assert_file_contains "$(env_file)" 'S3_ENDPOINT=http://ailab-garage:3900'
    assert_file_contains "$(env_file)" 'S3_ACCESS_KEY_ID=GKabc'
    assert_file_contains "$(env_file)" 'S3_SECRET_ACCESS_KEY=s3cr3t'
    assert_file_contains "$(env_file)" 'S3_BUCKET_LAKEHOUSE=lakehouse'
}

@test "with an external provider the user's settings are left alone" {
    external_env
    write_env 'GARAGE_S3_ACCESS_KEY=GKabc' 'GARAGE_S3_SECRET_KEY=s3cr3t'
    run lib 's3_sync_settings; s3_buckets'
    assert_success
    assert_output "lake
flow"
    assert_file_contains "$(env_file)" 'S3_ENDPOINT=https://s3.example.test'
    assert_file_contains "$(env_file)" 'S3_ACCESS_KEY_ID=AKIDEXAMPLE'
}

@test "an unknown provider is refused" {
    write_env 'S3_PROVIDER=azure'
    run lib 's3_sync_settings'
    assert_failure
    assert_output_contains "use 'garage' or 'external'"
}

@test "bad external settings are named" {
    write_env 'S3_PROVIDER=external' 'S3_ENDPOINT=https://s3.example.test/bucket' 'S3_REGION=x' \
        'S3_URL_STYLE=dns' 'S3_ACCESS_KEY_ID=a' 'S3_SECRET_ACCESS_KEY=b' 'S3_BUCKET_LAKEHOUSE=Bad_Name'
    run lib 's3_check_settings'
    assert_failure
    assert_output_contains 'without a bucket or path'
    assert_output_contains "use 'path' or 'vhost'"
    assert_output_contains "'Bad_Name' isn't a valid bucket name"
}

@test "the check writes and deletes a test object in each bucket" {
    external_env
    fake_rclone
    run lib 's3_verify'
    assert_success
    assert_called 'rcat --s3-no-check-bucket lab:lake/ailab-access-test-'
    assert_called 'deletefile --s3-no-check-bucket lab:flow/ailab-access-test-'
    refute_called 'mkdir'
    refute_called 'topsecret'
}

@test "a key that can't list buckets still passes" {
    external_env
    fake_rclone '*" lsd "*'
    run lib 's3_verify'
    assert_success
    assert_output_contains "can't list all buckets"
}

@test "a bucket that can't be created is listed for the user" {
    external_env
    fake_rclone '*" lsf lab:flow "*|*" mkdir "*'
    run lib 's3_verify'
    assert_failure
    assert_output_contains 'Create these buckets at your provider'
    assert_output_contains '      flow'
    assert_called 'mkdir lab:flow'
}

@test "a key that can't write fails the check" {
    external_env
    fake_rclone '*" rcat "*'
    run lib 's3_verify'
    assert_failure
    assert_output_contains "can't write and delete objects in: lake flow"
}

@test "every installable stack that needs object storage says what it was tested with" {
    run lib 'for s in "${STACK_ORDER[@]}"; do
        [[ ",${STACK_DEPENDS[$s]:-}," == *,object-storage,* ]] || continue
        case "${STACK_S3_TESTED[$s]:-}" in garage | garage,external) ;; *) echo "$s" ;; esac
    done'
    assert_success
    assert_output ""
}

@test "external storage satisfies the dependency in recommendations" {
    local profile="$BATS_TEST_TMPDIR/profile"
    printf '%s\n' ram_total_mb=32000 ram_available_mb=30000 cpus=8 arch=x86_64 os_supported=yes \
        disk_free_storage_gb=200 > "$profile"
    run lib 'recommend_stacks "$1" "" "" object-storage
        echo "${REC_VERDICT[object-storage]} ${REC_VERDICT[jupyter]}"
        rec_selectable local | grep -c object-storage || true' "$profile"
    assert_success
    assert_output "external recommended
0"
}

@test "external storage is placed on no server and opens no port" {
    write_env 'S3_PROVIDER=external'
    run lib 'SERVER_NAMES=(one); STACK_SERVER[object-storage]=one
        propose_placement
        echo "[${PLACE[object-storage]}] ${PLACE_WHY[object-storage]}"'
    assert_success
    assert_output "[] external S3 provider"
}
