#!/bin/sh
# SPDX-FileCopyrightText: The ilaro Authors
# SPDX-License-Identifier: 0BSD

# Packs a release: writes ilaro-VERSION.tar.gz and SHA256SUMS into the
# directory DIR.
#
#   dev/pack.sh VERSION DIR
#
# git archive takes the files, their modes and one timestamp from the commit
# HEAD, so the archive depends on nothing else of the checkout. Changes that
# are not committed would be missing from it and are refused.
set -eu

[ $# -eq 2 ] || { echo "Usage: dev/pack.sh VERSION DIR" >&2; exit 64; }
version=$1
printf '%s\n' "${version}" | grep -Eqx '[0-9]+[.][0-9]+[.][0-9]+' \
  || { echo "[ERROR] ${version} is no version of the form 2026.12.31120000" >&2; exit 1; }
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$2"
out=$(cd "$2" && pwd)
name="ilaro-${version}"

# What a release ships.
set -- bin LICENSE README.md
changed=$(git -C "${root}" status --porcelain -- "$@")
[ -z "${changed}" ] || { printf '[ERROR] commit these changes first, a release holds only what HEAD does:\n%s\n' "${changed}" >&2; exit 1; }
git -C "${root}" -c tar.umask=0022 archive --format=tar --prefix="${name}/" --output="${out}/${name}.tar" HEAD -- "$@"
gzip -9 -n -f "${out}/${name}.tar"
cd "${out}"
if command -v sha256sum > /dev/null 2>&1; then
  sha256sum "${name}.tar.gz" > SHA256SUMS
else
  shasum -a 256 "${name}.tar.gz" > SHA256SUMS
fi
