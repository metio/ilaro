#!/bin/sh
# SPDX-FileCopyrightText: The ilaro Authors
# SPDX-License-Identifier: 0BSD

# Tests a packed release as a machine receives it: checks SHA256SUMS in the
# directory DIR, unpacks the archive beside it and runs the test of every
# command from there. Without DIR it packs HEAD first.
#
#   dev/test-package.sh [DIR]
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
dir=${1:-}
if [ -z "${dir}" ]; then
  dir="${work}/dist"
  "${root}/dev/pack.sh" 0.0.0 "${dir}"
fi
(
  cd "${dir}"
  if command -v sha256sum > /dev/null 2>&1; then sha256sum --check SHA256SUMS; else shasum -a 256 --check SHA256SUMS; fi
)
mkdir "${work}/unpacked"
tar -xzf "${dir}"/ilaro-*.tar.gz -C "${work}/unpacked" --strip-components 1
[ "$(ls "${work}/unpacked/bin")" = "$(ls "${root}/bin")" ] \
  || { echo "[ERROR] the archive does not hold the commands of bin/" >&2; exit 1; }
"${root}/dev/test.sh" "${work}/unpacked/bin"
