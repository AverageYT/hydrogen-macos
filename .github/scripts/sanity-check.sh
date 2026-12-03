#!/bin/bash
set -exo pipefail

brew install quilt

source dev.sh

export QUILT_PATCHES="$PWD/patches"
export QUILT_SERIES="series.merged"

he setup | tee setup.log

if [ "$1" = "sub" ]; then
    he sub

    cd "$_src_dir"
    grep -q Hydrogen components/omnibox_strings.grdp
    exit 0
fi

if grep -E 'with fuzz|offset -?[0-9]+ lines?' setup.log; then
    echo "::warning::Some patches applied with fuzz or shifted line numbers"
fi

set +e
cd "$_src_dir"
SISO_PATH="$_siso_path" timeout 30 python3 "$_depot_tools_dir/autoninja.py" -C "$_out_dir" chrome chromedriver
_status_code=$?

if [ "$_status_code" != 124 ] && [ "$_status_code" != 0 ]; then
    echo "failed with status code $_status_code" >&2
    exit 1
fi
