#!/bin/sh
# SPDX-FileCopyrightText: The ilaro Authors
# SPDX-License-Identifier: 0BSD

# The checks are strings that ok() evaluates.
# shellcheck disable=SC2016,SC2119,SC2120,SC2329

# Runs bin/tik-rerun-mini, or the copy its argument names, against a
# fake gh and a fake tik-claude-mini in a throwaway home, with throwaway
# read and re-run tokens. jq is real. The fake gh answers the pull request
# and the workflow runs of a head from files, applying --jq the way gh does,
# raises the attempt of a run it is asked to start again and sets it going,
# and records its arguments and which token GH_TOKEN held; the fake
# tik-claude-mini answers status from a file and records every other call.
#
# Covered: the runs the diagnosis names start again and no other run of the
# head does, with one request each under the re-run token and every read
# under the read-only token; no token is in an argument, output or error and
# nothing is written to the ticket; --check starts nothing; a head gets one
# re-run per workflow, also after a new diagnosis or a close and reopen;
# refusals of a diagnosis that is missing, permits no re-run, is signed by
# another actor or names another head, of a run that is not of the head, ran
# for another event, is going or passed, of a closed pull request, one of
# another repository, and of token files that others may read or that are
# missing or empty; the usage errors, and the lock through lockf, or through
# flock where there is no lockf.

set -eu

script=${1:-$(cd "$(dirname "$0")/.." && pwd)/bin/tik-rerun-mini}
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
failures=0
# The script starts itself, as an installed copy does. TEST_SHELL names another
# shell to run it in; the script runs itself again under /bin/sh for the lock,
# so the copy under test gets that shell there as well.
shell=${TEST_SHELL:-}
if [ -n "${shell}" ]; then
  sed "s|/bin/sh \"\\\$0\"|${shell} \"\$0\"|" "${script}" > "${work}/tik-rerun-mini"
  script="${work}/tik-rerun-mini"
fi

HOME="${work}/home"
LOG="${work}/log"
WORK="${work}"
READ_TOKEN=github_pat_read000000000000000000000
RERUN_TOKEN=github_pat_rerun00000000000000000000
TIK_RERUN_SETTLE_SECONDS=0
export HOME LOG WORK READ_TOKEN RERUN_TOKEN TIK_RERUN_SETTLE_SECONDS
unset TIK_ROOT TIK_ACTOR TIK_KEY TIK_RERUN_MINI_LOCKED GH_TOKEN XDG_CACHE_HOME
bin="${HOME}/.local/share/metio/bin"
tokendir="${HOME}/.local/state/metio/github"
mkdir -p "${bin}" "${tokendir}" "${work}/bin"

id=0123abcd-0000-4000-8000-000000000001
url=https://github.com/metio/demo/pull/7
oid=abcdef0123456789abcdef0123456789abcdef01
other=1111111111111111111111111111111111111111
me=mac-mini-claude-resolver
cause="Verify, https://github.com/metio/demo/actions/runs/200/job/1; no runner took the job; outside the change"

cat > "${work}/bin/gh" << 'STUB'
#!/bin/sh
{
  case "${GH_TOKEN:-}" in
    "${READ_TOKEN}") echo "gh token=read host=${GH_HOST:-} $*" ;;
    "${RERUN_TOKEN}") echo "gh token=rerun host=${GH_HOST:-} $*" ;;
    *) echo "gh token=wrong $*" ;;
  esac
} >> "${LOG}"
[ "$1" = api ] || exit 2
expr=. path="" method=GET prev=""
for a in "$@"; do
  case "${prev}" in
    --jq) expr=${a} ;;
    --method) method=${a} ;;
    *) case "${a}" in repos/*) path=${a} ;; esac ;;
  esac
  prev=${a}
done
case "${method} ${path}" in
  "GET repos/metio/demo/pulls/7") jq -r "${expr}" "${WORK}/pr.json" ;;
  "GET repos/metio/demo/actions/runs?head_sha="*)
    head=${path#*head_sha=}
    jq --arg h "${head%%&*}" '{workflow_runs: map(select(.head_sha == $h))}' "${WORK}/runs.json" | jq -r "${expr}"
    ;;
  "POST repos/metio/demo/actions/runs/"*/rerun-failed-jobs)
    run=${path%/rerun-failed-jobs}
    run=${run##*/}
    if [ -e "${WORK}/rerun-fails" ]; then
      echo "gh: Resource not accessible by personal access token (HTTP 403)" >&2
      exit 1
    fi
    jq --argjson r "${run}" 'map(if .id == $r then .run_attempt += 1 | .status = "in_progress" | .conclusion = null else . end)' \
      "${WORK}/runs.json" > "${WORK}/runs.new"
    mv "${WORK}/runs.new" "${WORK}/runs.json"
    ;;
  "GET repos/metio/demo/actions/runs/"*)
    jq --argjson r "${path##*/}" '.[] | select(.id == $r)' "${WORK}/runs.json" | jq -r "${expr}"
    ;;
  *) exit 2 ;;
esac
STUB
cat > "${bin}/tik-claude-mini" << 'STUB'
#!/bin/sh
if [ "$1" = --print-actor ]; then echo mac-mini-claude-resolver; exit 0; fi
echo "tcm $*" >> "${LOG}"
[ "$1" = status ] || exit 2
cat "${WORK}/status.json"
STUB
chmod +x "${work}/bin/gh" "${bin}/tik-claude-mini"
PATH="${work}/bin:${PATH}"
export PATH

ok() {
  if eval "$2"; then
    echo "[OK] $1"
  else
    echo "[ERROR] $1" >&2
    sed 's/^/  | /' "${LOG}" "${work}/out" "${work}/err" >&2
    failures=$((failures + 1))
  fi
}

run() { # ARGS...: runs the script on a fresh log and prints its exit status.
  : > "${LOG}"
  set +e
  ${shell:+"${shell}"} "${script}" "$@" > "${work}/out" 2> "${work}/err"
  rc=$?
  set -e
  echo "${rc}"
}

# ticket DIAGNOSIS [HEAD] [ACTOR] [URL]: a feature ticket of metio/demo with
# that diagnosis, none when it is empty.
ticket() {
  jq -n --arg t "${id}" --arg d "$1" --arg h "${2:-${oid}}" --arg a "${3:-${me}}" --arg u "${4:-${url}}" \
    'def fact($v; $by): {status: "present", value: $v, by: $by};
     {ticket: $t, rules: {process: "feature"}, facts: ({
       "[:repo]": fact("demo"; "claude"),
       "[:pr :url]": fact($u; "mac-mini-claude-worker")}
       + (if $d == "" then {} else {
         "[:ci :head]": fact($h; $a),
         "[:ci :diagnosis]": fact($d; $a)} end))}' > "${work}/status.json"
}

pr() { # [STATE] [HEAD]
  jq -n --arg s "${1:-open}" --arg h "${2:-${oid}}" '{state: $s, head: {sha: $h}}' > "${work}/pr.json"
}

# runs LINE...: the workflow runs GitHub holds, each "id workflow event
# status conclusion attempt [head]".
runs() {
  printf '%s\n' "$@" | jq -Rn --arg h "${oid}" '[inputs | split(" ") | {id: (.[0] | tonumber), workflow_id: (.[1] | tonumber),
    event: .[2], status: .[3], conclusion: (if .[4] == "null" then null else .[4] end), run_attempt: (.[5] | tonumber),
    head_sha: (.[6] // $h)}]' > "${work}/runs.json"
}

# The head ran two workflows that failed and one that passed.
reset() {
  rm -f "${work}/rerun-fails"
  chmod 700 "${tokendir}"
  printf '%s\n' "${READ_TOKEN}" > "${tokendir}/read-token"
  printf '%s' "${RERUN_TOKEN}" > "${tokendir}/rerun-token"
  chmod 600 "${tokendir}/read-token" "${tokendir}/rerun-token"
  pr
  runs "200 10 pull_request completed failure 1" "201 11 pull_request completed failure 1" "202 12 pull_request completed success 1"
  ticket "rerun: 200; ${cause}"
}

# started RUN...: exactly these runs were asked to start again, in order.
started() {
  want=""
  for r in "$@"; do want="${want}${r} "; done
  got=$(sed -n 's|^gh token=rerun host=github.com api --method POST repos/metio/demo/actions/runs/\([0-9]*\)/rerun-failed-jobs$|\1|p' "${LOG}" | tr '\n' ' ')
  [ "${got}" = "${want}" ] && [ "$(grep -c 'POST' "${LOG}" || :)" = "$#" ]
}
# refused TEXT: exit 1 with that reason, and nothing started.
refused() { [ "${rc}" = 1 ] && grep -qF -- "$1" "${work}/err" && started && ! grep -q "token=rerun" "${LOG}"; }

# --- starting ---------------------------------------------------------------

reset
rc=$(run "${id}")
ok "the diagnosed run starts again, the other failed run of the head does not" '[ "${rc}" = 0 ] && started 200 && grep -q "^\[RERUN\] https://github.com/metio/demo/actions/runs/200: " "${work}/out"'
ok "the re-run token serves that one request, the read-only token every other" '[ "$(grep -c "token=rerun" "${LOG}")" = 1 ] && ! grep -q "token=wrong" "${LOG}" && [ "$(grep -c "token=read host=github.com" "${LOG}")" -ge 3 ]'
ok "no token in an argument, the output or an error" '! grep -qF -e "${READ_TOKEN}" -e "${RERUN_TOKEN}" "${LOG}" "${work}/out" "${work}/err"'
ok "the ticket is only read" '! grep "^tcm" "${LOG}" | grep -qv "^tcm status "'

for conclusion in cancelled timed_out; do
  reset
  runs "200 10 pull_request completed ${conclusion} 1"
  rc=$(run "${id}")
  ok "a run that ended as ${conclusion} starts again" '[ "${rc}" = 0 ] && started 200'
done

reset
ticket "rerun: 200, 201; ${cause}"
rc=$(run "${id}")
ok "two named runs both start" '[ "${rc}" = 0 ] && started 200 201'

reset
ticket "rerun: 202, 201; ${cause}"
rc=$(run "${id}")
ok "a refused run keeps no other from starting, exit 1" '[ "${rc}" = 1 ] && started 201 && grep -q "^\[REFUSED\] .*/202: it ended as success" "${work}/err"'

reset
rc=$(run "${id}" --check)
ok "--check: exit 0 and nothing started" '[ "${rc}" = 0 ] && started && grep -q "may be started again on ${oid}" "${work}/out" && ! grep -q "token=rerun" "${LOG}"'

reset
: > "${work}/rerun-fails"
rc=$(run "${id}")
ok "GitHub refuses the re-run: exit 1, and no [RERUN]" '[ "${rc}" = 1 ] && grep -q "^\[ERROR\] GitHub refused to start .*/200 again" "${work}/err" && ! grep -q RERUN "${work}/out"'

# --- once per head and workflow ---------------------------------------------

reset
rc=$(run "${id}")
rc=$(run "${id}")
ok "a second call while the run is going: refused" 'refused "it is still in_progress"'

runs "200 10 pull_request completed failure 2" "201 11 pull_request completed failure 1"
rc=$(run "${id}")
ok "a second call after the run failed again: refused" 'refused "its workflow has run 2 times on this head"'
rc=$(run "${id}" --check)
ok "and --check says so as well" 'refused "its workflow has run 2 times on this head"'

ticket "rerun: 200; a new diagnosis of the same head: ${cause}"
rc=$(run "${id}")
ok "a new diagnosis of the same head gives no second re-run" 'refused "its workflow has run 2 times on this head"'

ticket "rerun: 201; ${cause}"
rc=$(run "${id}")
ok "another workflow of the head keeps its own re-run" '[ "${rc}" = 0 ] && started 201'

reset
runs "200 10 pull_request completed failure 1" "300 10 pull_request completed failure 1"
rc=$(run "${id}")
ok "a run a close and reopen replaced: refused" 'refused "the run 300 of the same workflow replaced it"'
ticket "rerun: 300; ${cause}"
rc=$(run "${id}")
ok "the run after a close and reopen: refused, the head had its re-run" 'refused "its workflow has run 2 times on this head"'

# --- the diagnosis ----------------------------------------------------------

reset
ticket ""
rc=$(run "${id}")
ok "no diagnosis: refused before GitHub is read" 'refused "records no ci.diagnosis" && ! grep -q "^gh" "${LOG}"'

# bad NAME DIAGNOSIS: a diagnosis that permits no re-run.
bad() {
  reset
  ticket "$2"
  rc=$(run "${id}")
  ok "$1: refused before GitHub is read" 'refused "permits no re-run" && ! grep -q "^gh" "${LOG}"'
}
bad "a diagnosis without the marker" "${cause}"
bad "the marker inside the text" "do not follow rerun: 200; ${cause}"
bad "the marker on a later line" "${cause}
rerun: 200; ${cause}"
bad "a marker without a cause" "rerun: 200; "
bad "a marker without a run id" "rerun: ; ${cause}"
bad "a marker with a wrong separator" "rerun: 200 201; ${cause}"

reset
ticket "rerun: 200; ${cause}" "${oid}" mac-mini-claude-worker
rc=$(run "${id}")
ok "a diagnosis another actor signed: refused" 'refused "is not signed by ${me}"'

reset
ticket "rerun: 200; ${cause}" "${other}"
rc=$(run "${id}")
ok "a diagnosis of another head: refused" 'refused "diagnosed ${other}"'

reset
pr open "${other}"
rc=$(run "${id}")
ok "a head that moved after the diagnosis: refused" 'refused "is at ${other}"'

reset
ticket "rerun: 200; ${cause}" abcdef0
rc=$(run "${id}")
ok "an abbreviated ci.head: refused" 'refused "diagnosed abcdef0;"'

# --- the runs ---------------------------------------------------------------

reset
runs "200 10 merge_group completed failure 1 ${other}" "201 11 pull_request completed failure 1"
rc=$(run "${id}")
ok "a run of another head, as of the merge queue: refused" 'refused "it is no run of the head"'

reset
runs "200 10 workflow_dispatch completed failure 1"
rc=$(run "${id}")
ok "a run for another event: refused" 'refused "it ran for the event workflow_dispatch"'

reset
runs "200 10 pull_request queued null 1"
rc=$(run "${id}")
ok "a run that is still going: refused" 'refused "it is still queued"'

reset
ticket "rerun: 202; ${cause}"
rc=$(run "${id}")
ok "a run that passed: refused" 'refused "it ended as success"'

reset
echo '[]' > "${work}/runs.json"
rc=$(run "${id}")
ok "a head without runs: refused" 'refused "it is no run of the head"'

# --- the pull request, the tokens, usage and the lock ------------------------

reset
pr closed
rc=$(run "${id}")
ok "a closed pull request: refused" 'refused "${url} is closed"'

reset
ticket "rerun: 200; ${cause}" "${oid}" "${me}" https://github.com/metio/elsewhere/pull/7
rc=$(run "${id}")
ok "a pull request of another repository: refused before GitHub is read" 'refused "is not one of metio/demo" && ! grep -q "^gh" "${LOG}"'

reset
chmod 640 "${tokendir}/rerun-token"
rc=$(run "${id}")
ok "a re-run token others may read: refused" 'refused "rerun-token has mode -rw-r-----"'

reset
rm "${tokendir:?}/rerun-token"
rc=$(run "${id}")
ok "no re-run token: refused with its path" 'refused "${tokendir}/rerun-token does not exist"'

reset
: > "${tokendir}/read-token"
rc=$(run "${id}")
ok "an empty token: refused" 'refused "read-token is empty"'

reset
: > "${tokendir}/rerun-token"
rc=$(run "${id}")
ok "an empty re-run token: refused, nothing started" 'refused "rerun-token is empty"'

reset
ok "usage errors: exit 64" '[ "$(run)" = 64 ] && [ "$(run --check)" = 64 ] && [ "$(run "${id}" --force)" = 64 ] && [ "$(run "${id}" --check more)" = 64 ]'

reset
locker="flock"
if command -v lockf > /dev/null 2>&1; then locker="lockf -k"; fi
command -v "${locker%% *}" > /dev/null 2>&1 || { echo "[ERROR] neither lockf nor flock is on PATH" >&2; exit 1; }
lock="${HOME}/.cache/tik-rerun/${id}.lock"
mkdir -p "$(dirname "${lock}")"
${locker} "${lock}" sh -c ': > "$1"; while [ ! -e "$2" ]; do sleep 0.1; done' _ "${work}/held" "${work}/release" &
while [ ! -e "${work}/held" ]; do sleep 0.1; done
rc=$(run "${id}")
: > "${work}/release"
wait
ok "another tik-rerun-mini holds the ticket: exit 75, nothing started" '[ "${rc}" = 75 ] && started'

if [ "${failures}" -gt 0 ]; then
  echo "[ERROR] ${failures} checks failed" >&2
  exit 1
fi
echo "[OK] tik-rerun-mini starts only the runs a diagnosis of the standing head names, once per head"
