#!/bin/bash -eu
set -o pipefail

mkdir -p upload_build_resources
tar -c -f - build/src | zstd -vv -11 -T0 -o upload_build_resources/build_resources.tar.zst
(cd upload_build_resources && sha256sum build_resources.tar.zst > build_resources_sums.txt)
cp -p github_actions_retrieve_resources.log upload_build_resources/

ls -kahl upload_build_resources/
du -hs upload_build_resources/
