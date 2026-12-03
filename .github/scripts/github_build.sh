#!/bin/bash -eux

# Simple partitioned (2 of 3) build script for building Helium macOS binaries on GitHub Actions
# Resuming build script for macOS

_target_cpu="${1:-x86_64}"

if command -v greadlink >/dev/null 2>&1; then
  _root_dir="$(dirname "$(greadlink -f "$0")")"
elif command -v realpath >/dev/null 2>&1; then
  _root_dir="$(dirname "$(realpath "$0")")"
else
  _root_dir="$(python3 -c 'import os,sys; print(os.path.dirname(os.path.realpath(sys.argv[1])))' "$0")"
fi
# Schedule fork-specific translation units before compiling the full browser.
if [[ "${2:-}" == "compile" ]]; then
    targets=()
    targets_file=$(mktemp)
    trap 'rm -f "$targets_file"' EXIT
    ninja -C out/Default -t targets all > "$targets_file"

    for object in hydrogen_spaces_controller hydrogen_space_dock_view material_chrome_color_mixer material_tab_strip_color_mixer; do
        target=$(awk -v suffix="/$object.o:" 'substr($1, length($1) - length(suffix) + 1) == suffix {
            print substr($1, 1, length($1) - 1)
            exit
        }' "$targets_file")
        if [[ -z "$target" ]]; then
            echo "Missing expected Chromium object target for $object" >&2
            exit 1
        fi
        targets+=("$target")
    done

    ninja -C out/Default -k 0 "${targets[@]}" \
        gen/components/hydrogen_onboarding/resources/hydrogen_onboarding_generated.pak
    exec ninja -C out/Default chrome chromedriver
fi

_src_dir="$_root_dir/build/src"
if [[ -f "$_root_dir/epoch_job_start.txt" ]]; then
  epoch_job_start=$(cat "$_root_dir/epoch_job_start.txt")
  # GitHub's hard time limit is 6 h per job, we want to spare 1 h for steps before and after the build,
  # To get the remaining time for building we subtract 360*60s - 60*60s - (epoch_now - epoch_job_start)
  _remaining_time=$(( 360*60 - 60*60 - $(date +%s) + epoch_job_start ))
fi

cd "$_src_dir"

echo $(date +%s) | tee -a "$_root_dir/build_times_$_target_cpu.log"
echo "status=running" >> $GITHUB_OUTPUT

if [[ -z "${SCCACHE_DIR:-}${SCCACHE_GHA_ENABLED:-}${SCCACHE_WEBDAV_ENDPOINT:-}" ]]; then
    if [[ -n "${ACTIONS_CACHE_URL:-}" && -n "${ACTIONS_RUNTIME_TOKEN:-}" ]]; then
        export SCCACHE_GHA_ENABLED=on
        export SCCACHE_GHA_VERSION="$_target_cpu"
    else
        echo "GitHub Actions cache is unavailable; using sccache local disk cache" >&2
    fi
fi

export SCCACHE_WEBDAV_KEY_PREFIX="$_target_cpu"

set +e

timeout -k 7m -s SIGTERM "${_remaining_time:-19680}s" "$_root_dir/github_build.sh" "$_target_cpu" compile

_error_code="${?}"
if [[ "$_error_code" -eq 124 ]]; then
    exit 0
fi

if [[ "$_error_code" -ne 0 ]]; then
    exit "$_error_code"
fi

set -e

echo $(date +%s) | tee "$_root_dir/build_finished_$_target_cpu.log"
echo "status=finished" >> $GITHUB_OUTPUT
