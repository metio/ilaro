#!/bin/sh
# SPDX-FileCopyrightText: The ilaro Authors
# SPDX-License-Identifier: 0BSD

# Runs the test of every command in bin/, or in the directory the argument
# names, such as the bin/ of an unpacked release. A command without a test
# fails.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
bin=${1:-${root}/bin}
for command in "${bin}"/*; do
  test="${root}/tests/${command##*/}.test.sh"
  [ -f "${test}" ] || { echo "[ERROR] ${command} has no test ${test}" >&2; exit 1; }
  sh "${test}" "${command}"
done
