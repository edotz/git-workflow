#!/usr/bin/env bash
# Purpose: Check app git token-start, token-stop and the session-start hook token-service against a stub docker: the
#          compose arguments, a running and a stopped service, every refusal, a hook that stays silent and a hook that
#          returns within its bound. A temporary plugin root and temporary projects stand in for the real ones.
# Usage: bash tests/token-service/start-stop.sh
# Arguments: none; BU_ROOT must be set (the framework shell sets it); no Docker is needed, the stub is the only docker
# Output: one line per case, ok or FAIL; the case of the slow compose takes about 20 seconds
# Exit codes: 0 all cases hold, 1 a case failed
set -euo pipefail
# The framework takes an exported PROJECT_ROOT before the working directory; the temporary projects are the working directories.
unset PROJECT_ROOT AOS_ROOT SESSION_DIR AOS_TIER_CHAIN
: "${BU_ROOT:?BU_ROOT must be set}"

root="$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd -P)"
start="${root}/bin/modules/git/token-start.sh"
stop="${root}/bin/modules/git/token-stop.sh"
hook="${root}/bin/hooks/session-start/token-service"
failed=0
rc=0
out=""
all_out=""
run_arg=""

case_result() {
  if [[ "$2" == "yes" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1"
    failed=1
  fi
}

work="$(mktemp -d)"
finish() { rm -rf "$work"; }
trap finish EXIT

# The plugin root of the run: no .git, so the real .env of the plugin cannot be read by mistake.
plugin="${work}/plugin"
mkdir -p "${plugin}/.agentic-os"
: > "${plugin}/docker-compose.yaml"
: > "${plugin}/.env.defaults"
app_id="483920175"
key="${plugin}/sentinel-key.pem"
printf 'sentinel\n' > "$key"
compose="compose -f ${plugin}/docker-compose.yaml --project-directory ${plugin} --env-file ${plugin}/.env.defaults"

# PATH of the runs: the stub docker and links to the basic tools only, so no real docker can be reached.
stubdir="${work}/stub"
tools="${work}/tools"
mkdir "$stubdir" "$tools"
for tool in bash env git jq yq timeout sleep cat grep sed awk tr sort head tail mkdir rm cp mv date id dirname basename \
  tee wc cut readlink realpath mktemp uname hostname chmod flock envsubst find xargs ls touch ln stat sha256sum expr; do
  ln -s "$(command -v "$tool")" "${tools}/${tool}"
done
export STUB_LOG="${work}/docker.log"
cat > "${stubdir}/docker" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >> "${STUB_LOG:?}"
if [[ "${1:-}" == "info" ]]; then exit "${STUB_INFO:-0}"; fi
mode=""
for arg in "$@"; do
  case "$arg" in
    ps | up | stop) mode="$arg"; break ;;
  esac
done
app=unset
key=unset
if [[ -n "${TOKEN_SERVICE_APP_ID:-}" ]]; then app=set; fi
if [[ -n "${TOKEN_SERVICE_KEY_FILE:-}" ]]; then key=set; fi
printf 'env-seen app=%s key=%s\n' "$app" "$key" >> "$STUB_LOG"
case "$mode" in
  ps)
    case "${STUB_PS:-none}" in
      id) echo abc123 ;;
      fail) exit 1 ;;
    esac
    ;;
  up) sleep "${STUB_UP_SLEEP:-0}"; exit "${STUB_UP:-0}" ;;
  stop) exit "${STUB_STOP:-0}" ;;
esac
exit 0
STUB
chmod +x "${stubdir}/docker"

# The framework root of the hook cases: the hook runs ${BU_ROOT}/app git token-start, which here is the real command.
fake="${work}/fake"
mkdir "$fake"
for dir in lib config adapters runtime modules; do
  ln -s "${BU_ROOT}/${dir}" "${fake}/${dir}"
done
printf '#!/bin/bash\nprintf called >> "${APP_MARK:?}"\nshift 2\nBU_ROOT="${REAL_BU_ROOT:?}" exec bash "${TOKEN_START_SCRIPT:?}" "$@"\n' > "${fake}/app"

mkproject() {
  mkdir -p "$1/.agentic-os"
  git init -q --template= -b master "$1"
  if [[ -n "${2:-}" ]]; then
    git -C "$1" remote add origin "$2"
  fi
}
gh_project="${work}/gh"
gh_other="${work}/gh-other"
foreign="${work}/foreign"
norepo="${work}/norepo"
mkproject "$gh_project" git@github.com:acme/app.git
mkproject "$gh_other" https://github.com/acme/other.git
mkproject "$foreign" git@git.example.com:acme/app.git
mkdir -p "${norepo}/.agentic-os"

write_env() { printf '%s\n' "$@" > "${plugin}/.env"; }
default_env() { write_env "TOKEN_SERVICE_APP_ID=${app_id}" "TOKEN_SERVICE_KEY_FILE=${key}"; }

# run <dir> <script> [NAME=value ...]: the script in the directory with a clean environment; sets rc and out.
run() {
  local dir="$1" script="$2"
  shift 2
  : > "$STUB_LOG"
  rc=0
  out="$(cd "$dir" && env -i HOME="$work" GIT_CONFIG_NOSYSTEM=1 PATH="${stubdir}:${tools}" BU_ROOT="$BU_ROOT" PLUGIN_ROOT="$plugin" \
    PLUGIN_LIB="${root}/bin/lib" STUB_LOG="$STUB_LOG" "$@" bash "$script" ${run_arg:+"$run_arg"} </dev/null 2>&1)" || rc=$?
  all_out+="${out}"$'\n'
}

has() { grep -qF -- "$1" "$STUB_LOG"; }

# refuse_start <name> <exit code> <text of the message> <dir> [NAME=value ...]
refuse_start() {
  local name="$1" want_rc="$2" want_text="$3" dir="$4" ok=yes
  shift 4
  run "$dir" "$start" "$@"
  if [[ "$rc" -ne "$want_rc" || "$out" != *"$want_text"* ]]; then ok=no; fi
  if has "up -d"; then ok=no; fi
  case_result "start refuses ${name}: exit ${want_rc}, a reason, no up call" "$ok"
}

docker_found="$(env -i PATH="${stubdir}:${tools}" bash -c 'command -v docker')"
case_result "the stub is the only docker on the PATH of the runs" "$([[ "$docker_found" == "${stubdir}/docker" ]] && echo yes || echo no)"

default_env
run "$gh_project" "$start" STUB_PS=none
first_calls="$(grep -F "compose" "$STUB_LOG" || true)"
ok=yes
if [[ "$rc" -ne 0 || "$out" != "token-start: token-service started" ]]; then ok=no; fi
if ! has "${compose} --env-file ${plugin}/.env ps --status running --quiet token-service"; then ok=no; fi
if ! has "${compose} --env-file ${plugin}/.env up -d token-service"; then ok=no; fi
if has "--build"; then ok=no; fi
case_result "start in a github.com project asks ps, then runs up -d token-service, never --build, and prints one line" "$ok"

run "$gh_project" "$start" STUB_PS=none TOKEN_SERVICE_APP_ID=shell-app TOKEN_SERVICE_KEY_FILE=/shell/key
seen="$(grep -cF "env-seen app=unset key=unset" "$STUB_LOG" || true)"
case_result "the App and the key file of the shell do not reach compose" "$([[ "$rc" -eq 0 && "$seen" -eq 2 ]] && echo yes || echo no)"

run "$gh_other" "$start" STUB_PS=none
second_calls="$(grep -F "compose" "$STUB_LOG" || true)"
case_result "start from another working directory sees the same compose arguments" "$([[ "$rc" -eq 0 && -n "$first_calls" && "$first_calls" == "$second_calls" ]] && echo yes || echo no)"

run "$gh_project" "$start" STUB_PS=id
ok=yes
if [[ "$rc" -ne 0 || "$out" != *"already running"* ]]; then ok=no; fi
if has "up -d"; then ok=no; fi
case_result "a running service is kept: ps prints an id, start says so and makes no up call" "$ok"

run "$gh_project" "$start" STUB_PS=none STUB_UP=1
case_result "start refuses when compose up fails: exit 1 and a reason" "$([[ "$rc" -eq 1 && "$out" == *"could not start"* ]] && echo yes || echo no)"

refuse_start "when docker info fails" 1 "Docker is not running" "$gh_project" STUB_INFO=1
refuse_start "when ps fails" 1 "could not read the state" "$gh_project" STUB_PS=fail
rm -f "${plugin}/.env"
refuse_start "a missing .env, read in the temporary plugin root" 4 "${plugin}/.env" "$gh_project"
write_env "TOKEN_SERVICE_APP_ID=" "TOKEN_SERVICE_KEY_FILE=${key}"
refuse_start "an empty App ID" 3 "must be set" "$gh_project"
write_env "TOKEN_SERVICE_APP_ID=${app_id}" "TOKEN_SERVICE_KEY_FILE="
refuse_start "an empty key file setting" 3 "must be set" "$gh_project"
write_env "TOKEN_SERVICE_APP_ID=${app_id}" "TOKEN_SERVICE_KEY_FILE=keys/app.pem"
refuse_start "a relative key path" 3 "absolute path" "$gh_project"
write_env "TOKEN_SERVICE_APP_ID=${app_id}" "TOKEN_SERVICE_KEY_FILE=${work}/missing.pem"
refuse_start "a key path that is not a file" 3 "is not a file" "$gh_project"
default_env
refuse_start "a project whose origin is not on github.com" 3 "no github.com remote origin" "$foreign"
case_result "the non-GitHub project reaches no docker at all" "$([[ ! -s "$STUB_LOG" ]] && echo yes || echo no)"
refuse_start "a directory that is no repository" 3 "no github.com remote origin" "$norepo"
run_arg=extra
refuse_start "an argument" 2 "takes no argument" "$gh_project" STUB_PS=none
run_arg=""

run "$norepo" "$stop" STUB_PS=none
ok=yes
if [[ "$rc" -ne 0 || "$out" != *"not running"* ]]; then ok=no; fi
if has "stop token-service"; then ok=no; fi
case_result "stop finds no running service: exit 0, says so, makes no stop call, in any directory" "$ok"

run "$norepo" "$stop" STUB_PS=id
ok=yes
if [[ "$rc" -ne 0 || "$out" != "token-stop: token-service stopped" ]]; then ok=no; fi
if ! has "${compose} --env-file ${plugin}/.env ps --status running --quiet token-service"; then ok=no; fi
if ! has "${compose} --env-file ${plugin}/.env stop token-service"; then ok=no; fi
case_result "stop asks ps, then runs stop token-service with the same compose form, and prints one line" "$ok"

rm -f "${plugin}/.env"
run "$norepo" "$stop" STUB_PS=id
ok=yes
if [[ "$rc" -ne 0 ]] || ! has "${compose} stop token-service"; then ok=no; fi
case_result "stop does not need the .env of the plugin root" "$ok"
default_env

run "$norepo" "$stop" STUB_PS=fail
case_result "stop refuses when ps fails: exit 1" "$([[ "$rc" -eq 1 && "$out" == *"could not read the state"* ]] && echo yes || echo no)"

run "$norepo" "$stop" STUB_PS=id STUB_STOP=1
case_result "stop refuses when compose stop fails: exit 1" "$([[ "$rc" -eq 1 && "$out" == *"could not stop"* ]] && echo yes || echo no)"

run "$norepo" "$stop" STUB_INFO=1
ok=yes
if [[ "$rc" -ne 0 || "$out" != *"Docker is not running"* ]]; then ok=no; fi
if has "compose"; then ok=no; fi
case_result "stop with Docker not running is no failure and makes no compose call" "$ok"

# run_hook <dir> [NAME=value ...]: the hook with the stand-in framework root; sets rc and out. The stand-in app marks
# that the hook reached it.
run_hook() {
  local dir="$1"
  shift
  rm -f "${work}/app.mark"
  run "$dir" "$hook" BU_ROOT="$fake" REAL_BU_ROOT="$BU_ROOT" TOKEN_START_SCRIPT="$start" APP_MARK="${work}/app.mark" "$@"
}

# silent_hook <name> <dir> <call> [NAME=value ...]: exit 0, no output, the hook reached app, and the stub log shows the
# call the branch ends in (text <call>), or no docker call at all for NONE.
silent_hook() {
  local name="$1" dir="$2" call="$3" ok=yes
  shift 3
  run_hook "$dir" "$@"
  if [[ "$rc" -ne 0 || -n "$out" || ! -f "${work}/app.mark" ]]; then ok=no; fi
  if [[ "$call" == NONE ]]; then
    if [[ -s "$STUB_LOG" ]]; then ok=no; fi
  elif ! has "$call"; then
    ok=no
  fi
  case_result "hook ${name}: exit 0, no output, reached token-start and the call of its branch" "$ok"
}

silent_hook "starts the service" "$gh_project" "${compose} --env-file ${plugin}/.env up -d token-service" STUB_PS=none
silent_hook "with the service already running" "$gh_project" "${compose} --env-file ${plugin}/.env ps --status running --quiet token-service" STUB_PS=id
silent_hook "in a project whose origin is not on github.com" "$foreign" NONE STUB_PS=none
silent_hook "with Docker not running" "$gh_project" "info" STUB_INFO=1
silent_hook "when compose up fails" "$gh_project" "up -d token-service" STUB_PS=none STUB_UP=1
rm -f "${plugin}/.env"
silent_hook "without the .env of the plugin root" "$gh_project" NONE STUB_PS=none
default_env

SECONDS=0
run_hook "$gh_project" STUB_PS=none STUB_UP_SLEEP=40
elapsed="$SECONDS"
case_result "hook returns after the bound of 20 seconds with a slow compose: exit 0, no output (took ${elapsed}s)" "$([[ "$rc" -eq 0 && -z "$out" && "$elapsed" -ge 19 && "$elapsed" -le 30 ]] && echo yes || echo no)"

leaked=no
for secret in "$app_id" "$key" "keys/app.pem" "${work}/missing.pem"; do
  if [[ "$all_out" == *"$secret"* ]]; then leaked=yes; fi
done
case_result "no output of any case holds the App ID or a key path of the .env" "$([[ "$leaked" == no ]] && echo yes || echo no)"

exit "$failed"
