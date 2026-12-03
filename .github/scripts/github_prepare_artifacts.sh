#!/bin/bash -eu
set -o pipefail
# Simple script for packing Helium macOS build artifacts on GitHub Actions

_target_cpu="${1:-x86_64}"

if command -v greadlink >/dev/null 2>&1; then
  _root_dir="$(dirname "$(greadlink -f "$0")")"
elif command -v realpath >/dev/null 2>&1; then
  _root_dir="$(dirname "$(realpath "$0")")"
else
  _root_dir="$(python3 -c 'import os,sys; print(os.path.dirname(os.path.realpath(sys.argv[1])))' "$0")"
fi
_main_repo="$_root_dir/helium-chromium"
_src_dir="$_root_dir/build/src"

# If build finished successfully
if [[ -f "$_root_dir/build_finished_$_target_cpu.log" ]] ; then
  # For packaging
  _helium_version=$(python3 "$_main_repo/utils/hydrogen_version.py" --tree "$_main_repo" --platform-tree "$_root_dir" --print)

  _file_name="hydrogen_${_helium_version}_${_target_cpu}-macos.dmg"
  _hash_name="${_file_name}.hashes.md"

  cd "$_src_dir"

  xattr -cs out/Default/Hydrogen.app

  # Developer ID signing is optional for build artifacts.
  if [[ -n "${MACOS_CERTIFICATE_NAME:-}" ]]; then
    : "${MACOS_CERTIFICATE:?Missing Developer ID certificate}"
    : "${MACOS_CI_KEYCHAIN_PWD:?Missing CI keychain password}"
    printf '%s' "$MACOS_CERTIFICATE" | base64 --decode > "$TMPDIR/certificate.p12"

    security create-keychain -p "$MACOS_CI_KEYCHAIN_PWD" build.keychain
    security default-keychain -s build.keychain
    security unlock-keychain -p "$MACOS_CI_KEYCHAIN_PWD" build.keychain
    security import "$TMPDIR/certificate.p12" -k build.keychain -P "$MACOS_CERTIFICATE_PWD" -T /usr/bin/codesign
    rm -f "$TMPDIR/certificate.p12"
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$MACOS_CI_KEYCHAIN_PWD" build.keychain

    if [[ -n "${PROD_MACOS_SPECIAL_ENTITLEMENTS_PROFILE_B64:-}" ]]; then
      PROD_MACOS_SPECIAL_ENTITLEMENTS_PROFILE_PATH=$(mktemp)
      export PROD_MACOS_SPECIAL_ENTITLEMENTS_PROFILE_PATH
      printf '%s' "$PROD_MACOS_SPECIAL_ENTITLEMENTS_PROFILE_B64" |
        base64 --decode > "$PROD_MACOS_SPECIAL_ENTITLEMENTS_PROFILE_PATH"
    fi
  fi

  export OUT_DMG_PATH="$_root_dir/$_file_name"
  export NEEDS_APPDMG=1
  "$_root_dir/sign_and_package_app.sh"

  if ! [ -z "${PROD_MACOS_SPECIAL_ENTITLEMENTS_PROFILE_B64:-}" ]; then
    rm -f "$PROD_MACOS_SPECIAL_ENTITLEMENTS_PROFILE_PATH"
  fi

  cd "$_root_dir"
  echo -e "md5: \nsha1: \nsha256: " | tee ./hash_types.txt
  { md5sum "$_file_name" ; sha1sum "$_file_name" ; sha256sum "$_file_name" ; } | tee ./sums.txt

  _hash_md=$(paste ./hash_types.txt ./sums.txt | awk '{print $1 " " $2}')

  echo "file_name=$_file_name" >> $GITHUB_OUTPUT

  _gh_run_href="https://github.com/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}"

  printf '[Hashes](https://en.wikipedia.org/wiki/Cryptographic_hash_function) for the disk image `%s`: \n' "$_file_name" | tee -a ./${_hash_name}
  printf '\n```\n%s\n```\n' "$_hash_md" | tee -a ./${_hash_name}

  # Use separate folder for build product, so that it can be used as individual asset in case the release action fails
  mkdir -p release_asset
  mv -vn ./*.dmg release_asset/ || true

  if [[ -n "${MACOS_CERTIFICATE_NAME:-}" &&
        -d "$_src_dir/out/Default/Hydrogen.app/Contents/Frameworks/Hydrogen Framework.framework/Frameworks/Sparkle.framework" ]]; then
    if [[ "$_target_cpu" == "x86_64" ]]; then
      DELTA_ARG="--x86"
    else
      DELTA_ARG="--arm"
    fi
    if ! ./github_prep_sparkle_deltas.sh "$DELTA_ARG" "./release_asset/$_file_name" --out ./release_asset; then
      echo "::warning::Could not generate Sparkle deltas"
    fi
  fi

  ls -kahl release_asset/
  du -hs release_asset/
fi

if [[ ! -f "build_finished_$_target_cpu.log" ]]; then
  gsync --file-system "$_src_dir"
  mkdir -p upload_part_build
  tar -C build -c -f - src | zstd -vv -11 -T0 -o upload_part_build/build_src.tar.zst
  (cd upload_part_build && sha256sum build_src.tar.zst > sums.txt)
fi

mkdir -p upload_logs
mv ./*.log upload_logs/

ls -kahl upload_logs/
du -hs upload_logs/

echo "ready for upload action"
