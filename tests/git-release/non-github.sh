#!/usr/bin/env bash
# Purpose: Check app git release on an origin that is not on github.com: the dry run, the apply against a local bare
#          repository, the repeat, a rejected push and its rerun, two components with a rejected second push, and that
#          a github.com origin and a repository without an origin keep their path.
# Usage: bash tests/git-release/non-github.sh
# Arguments: none; BU_ROOT must be set (the framework shell sets it)
# Needs: git, docker (the release commit runs in the tool image), node_modules of the plugin (commitlint)
# Output: one line per case, ok or FAIL
# Exit codes: 0 all cases hold, 1 a case failed
# Not covered: a push over SSH to a real host and the apply on a real github.com origin (the first real release is
#              the live proof). The curl stub is reached only after a gh login, which the gh stub refuses, so only the gh
#              half of "no gh or curl call" has a positive control (the github.com apply case).
set -euo pipefail
# The framework takes an exported PROJECT_ROOT before the working directory; the throwaway repository is the working directory.
unset PROJECT_ROOT AOS_ROOT SESSION_DIR AOS_TIER_CHAIN GH_TOKEN GITHUB_TOKEN
# Neither the global git config nor a real token service of the developer is reachable.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export TOKEN_SERVICE_URL=http://127.0.0.1:9

root="$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd -P)"
export PLUGIN_ROOT="$root"
export PLUGIN_LIB="${PLUGIN_ROOT}/bin/lib"
release="${root}/bin/modules/git/release.sh"
failed=0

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

# gh and curl on the host path only log their call: a release that asks the token service or GitHub from the host
# leaves a line in the log, and the stub fails the call. The tool image does not see these stubs.
stubs="${work}/stubs"
calls="${work}/calls.log"
mkdir "$stubs"
for tool in gh curl; do
  printf '#!/bin/sh\necho "%s $*" >> "%s"\nexit 1\n' "$tool" "$calls" > "${stubs}/${tool}"
  chmod +x "${stubs}/${tool}"
done
export PATH="${stubs}:${PATH}"

no_calls() { [[ ! -s "$calls" ]]; }
calls_hold() { [[ -s "$calls" ]] && grep -q "$1" "$calls"; }

new_repo() {
  git init -q -b master "$1"
  git -C "$1" config user.name "Test Developer"
  git -C "$1" config user.email dev@example.test
  git -C "$1" config core.hooksPath /dev/null
  mkdir "${1}/.agentic-os"
  return 0
}

# A bare repository whose pre-receive hook rejects every pushed ref that matches the pattern while the flag file exists.
# Args: $1 - directory  $2 - ref pattern of the case statement  $3 - flag file
new_bare() {
  git init -q --bare -b master "$1"
  printf '#!/bin/sh\nwhile read -r old new ref; do\n  case "$ref" in\n    %s)\n      if [ -e "%s" ]; then\n        echo "rejected by the hook of the test" >&2\n        exit 1\n      fi ;;\n  esac\ndone\nexit 0\n' "$2" "$3" > "${1}/hooks/pre-receive"
  chmod +x "${1}/hooks/pre-receive"
  return 0
}

run_release() {
  local dir="$1"
  shift
  (cd "$dir" && env GIT_WORKFLOW_MAIN_BRANCH=master bash "$release" "$@" 2>&1)
}

# A commit on the host without the hooks of the repository.
host_commit() {
  git -C "$1" -c core.hooksPath=/dev/null commit -q "${@:2}"
}

snapshot() {
  printf '%s|%s|%s' "$(git -C "$1" rev-parse HEAD)" "$(git -C "$1" tag | tr '\n' ' ')" "$(git -C "$1" status --porcelain)"
}

readonly remote_text="origin is not on github.com: no token, no GitHub Release, the push runs on this machine with your credentials"

# ---------------------------------------------------------------------------------------------------------------
# One component, a bare repository as the origin
# ---------------------------------------------------------------------------------------------------------------
single="${work}/single"
bare="${work}/single.git"
flag="${work}/reject-single"
new_repo "$single"
new_bare "$bare" 'refs/*' "$flag"
printf '{"name":"o","version":"1.0.0"}\n' > "${single}/package.json"
printf '# Widget\n<!-- release:start -->\nVersion 1.0.0\n<!-- release:end -->\n' > "${single}/README.md"
printf 'components:\n  - name: object\n    paths: ["."]\n    version_files: [package.json]\n' > "${single}/components.yaml"
git -C "$single" add .
host_commit "$single" -m "chore: init"
git -C "$single" tag v1.0.0
git -C "$single" remote add origin "$bare"
git -C "$single" push -q origin master refs/tags/v1.0.0
echo a > "${single}/a"
git -C "$single" add a
host_commit "$single" -m "feat: add a"
before_dry="$(snapshot "$single")"

rc=0
out="$(run_release "$single" --dry-run)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == *"$remote_text"* && "$out" == *"v1.1.0"* && "$out" == *"package.json"* ]]; then ok=yes; fi
case_result "the dry run names the origin that is not on github.com and the release" "$ok"

ok=no
if [[ "$before_dry" == "$(snapshot "$single")" ]] && no_calls; then ok=yes; fi
case_result "the dry run changes nothing and calls neither gh nor curl" "$ok"

# The hooks of the repository must stay out of the release: the commit and the push would fail on them.
printf '#!/bin/sh\ntouch "%s/pre-commit-ran"\nexit 1\n' "$work" > "${single}/.git/hooks/pre-commit"
printf '#!/bin/sh\ntouch "%s/pre-push-ran"\nexit 1\n' "$work" > "${single}/.git/hooks/pre-push"
chmod +x "${single}/.git/hooks/pre-commit" "${single}/.git/hooks/pre-push"
git -C "$single" config --unset core.hooksPath

rc=0
out="$(run_release "$single" --apply)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == *"release commit"* && "$out" == *"v1.1.0 skipped: the remote origin is not on github.com"* ]]; then ok=yes; fi
case_result "apply exits 0, makes the release commit and skips the GitHub Release with its reason" "$ok"

ok=no
if [[ "$(git -C "$single" log -1 --format=%s)" == "chore(object): release v1.1.0" \
  && "$(git -C "$single" rev-parse "refs/tags/v1.1.0^{commit}")" == "$(git -C "$single" rev-parse HEAD)" \
  && "$(git -C "$bare" rev-parse refs/heads/master)" == "$(git -C "$single" rev-parse HEAD)" \
  && "$(git -C "$bare" rev-parse "refs/tags/v1.1.0^{commit}")" == "$(git -C "$single" rev-parse HEAD)" ]]; then ok=yes; fi
case_result "apply pushed the release commit and the tag to the origin from the host" "$ok"

ok=no
if no_calls; then ok=yes; fi
case_result "apply asked neither the token service nor gh from the host" "$ok"

ok=no
if [[ ! -e "${work}/pre-commit-ran" && ! -e "${work}/pre-push-ran" ]]; then ok=yes; fi
case_result "neither the release commit nor the host push ran a hook of the repository" "$ok"

ok=no
if [[ "$(<"${single}/README.md")" == *"Version 1.1.0"* && "$(<"${single}/README.md")" != *"[Release"* \
  && -f "${single}/CHANGELOG.md" ]] && grep -Eq '"version": ?"1.1.0"' "${single}/package.json"; then ok=yes; fi
case_result "the README gets the version line only, no link, and the version file and the CHANGELOG are written" "$ok"

count="$(git -C "$single" rev-list --count HEAD)"
rc=0
out="$(run_release "$single" --apply)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$(git -C "$single" rev-list --count HEAD)" -eq "$count" && "$out" == *"v1.1.0 skipped"* && "$out" == *"master and v1.1.0"* \
  && "$out" != *"release commit"* ]] && no_calls; then ok=yes; fi
case_result "a repeated apply makes no commit and pushes the pending tag again" "$ok"

# A rejected push leaves the release commit and the tag local; the apply after the cause is gone pushes them.
echo b >> "${single}/a"
git -C "$single" add a
host_commit "$single" -m "feat: extend a"
: > "$flag"
rc=0
out="$(run_release "$single" --apply)" || rc=$?
ok=no
if [[ "$rc" -ne 0 && "$out" == *"the push to origin failed"* && "$out" == *"v1.2.0 stay local"* \
  && "$(git -C "$single" log -1 --format=%s)" == "chore(object): release v1.2.0" ]] \
  && git -C "$single" rev-parse --verify --quiet refs/tags/v1.2.0 >/dev/null \
  && ! git -C "$bare" rev-parse --verify --quiet refs/tags/v1.2.0 >/dev/null; then ok=yes; fi
case_result "a rejected push fails with one line, and the release commit and the tag stay local" "$ok"

rm -f "$flag"
count="$(git -C "$single" rev-list --count HEAD)"
rc=0
out="$(run_release "$single" --apply)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$(git -C "$single" rev-list --count HEAD)" -eq "$count" \
  && "$(git -C "$bare" rev-parse "refs/tags/v1.2.0^{commit}")" == "$(git -C "$single" rev-parse HEAD)" \
  && "$(git -C "$bare" rev-parse refs/heads/master)" == "$(git -C "$single" rev-parse HEAD)" ]] && no_calls; then ok=yes; fi
case_result "the next apply finds the tag pending and pushes it without a second release commit" "$ok"

# ---------------------------------------------------------------------------------------------------------------
# Two components: the push of the second is rejected after the first one is pushed
# ---------------------------------------------------------------------------------------------------------------
rm -f "$calls"
multi="${work}/multi"
multi_bare="${work}/multi.git"
multi_flag="${work}/reject-web"
new_repo "$multi"
new_bare "$multi_bare" 'refs/tags/web/*' "$multi_flag"
mkdir "${multi}/api" "${multi}/web"
printf '{"name":"api","version":"1.0.0"}\n' > "${multi}/api/package.json"
printf '{"name":"web","version":"2.0.0"}\n' > "${multi}/web/package.json"
cat > "${multi}/components.yaml" <<'YAML'
components:
  - name: api
    paths: [api]
    version_files: [api/package.json]
  - name: web
    paths: [web]
    version_files: [web/package.json]
YAML
git -C "$multi" add .
host_commit "$multi" -m "chore: init"
git -C "$multi" tag api/v1.0.0
git -C "$multi" tag web/v2.0.0
git -C "$multi" remote add origin "$multi_bare"
git -C "$multi" push -q origin master refs/tags/api/v1.0.0 refs/tags/web/v2.0.0
echo a > "${multi}/api/a"
git -C "$multi" add api/a
host_commit "$multi" -m "feat: add a"
echo w > "${multi}/web/w"
git -C "$multi" add web/w
host_commit "$multi" -m "fix: repair w"

: > "$multi_flag"
rc=0
out="$(run_release "$multi" --apply)" || rc=$?
ok=no
if [[ "$rc" -ne 0 && "$out" == *"api/v1.1.0 skipped: the remote origin is not on github.com"* \
  && "$out" == *"the push to origin failed"* && "$out" == *"web/v2.0.1 stay local"* ]] \
  && git -C "$multi_bare" rev-parse --verify --quiet refs/tags/api/v1.1.0 >/dev/null \
  && ! git -C "$multi_bare" rev-parse --verify --quiet refs/tags/web/v2.0.1 >/dev/null \
  && git -C "$multi" rev-parse --verify --quiet refs/tags/web/v2.0.1 >/dev/null; then ok=yes; fi
case_result "the push of the second component is rejected: the first tag is on the origin, the second stays local" "$ok"

rm -f "$multi_flag"
count="$(git -C "$multi" rev-list --count HEAD)"
rc=0
out="$(run_release "$multi" --apply)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$(git -C "$multi" rev-list --count HEAD)" -eq "$count" \
  && "$(git -C "$multi_bare" rev-parse "refs/tags/web/v2.0.1^{commit}")" == "$(git -C "$multi" rev-parse HEAD)" \
  && "$(git -C "$multi_bare" rev-parse refs/heads/master)" == "$(git -C "$multi" rev-parse HEAD)" ]] && no_calls; then ok=yes; fi
case_result "the rerun pushes the rest as a pending tag and makes no further release commit" "$ok"

# ---------------------------------------------------------------------------------------------------------------
# A github.com origin and no origin keep their path
# ---------------------------------------------------------------------------------------------------------------
rm -f "$calls"
plain_repo() {
  new_repo "$1"
  printf '{"name":"o","version":"1.0.0"}\n' > "${1}/package.json"
  printf 'components:\n  - name: object\n    paths: ["."]\n    version_files: [package.json]\n' > "${1}/components.yaml"
  git -C "$1" add .
  host_commit "$1" -m "chore: init"
  git -C "$1" tag v1.0.0
  echo a > "${1}/a"
  git -C "$1" add a
  host_commit "$1" -m "feat: add a"
  return 0
}

hub="${work}/hub"
plain_repo "$hub"
git -C "$hub" remote add origin "https://github.com/acme/widget.git"
before_hub="$(snapshot "$hub")"

rc=0
out="$(run_release "$hub" --dry-run)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == *"v1.1.0"* && "$out" != *"not on github.com"* ]]; then ok=yes; fi
case_result "a github.com origin: the dry run has no origin line" "$ok"

rc=0
out="$(run_release "$hub" --apply)" || rc=$?
ok=no
if [[ "$rc" -ne 0 && "$out" != *"not on github.com"* && "$before_hub" == "$(snapshot "$hub")" ]] && calls_hold 'gh auth token'; then ok=yes; fi
case_result "a github.com origin: apply still starts with the token request (gh auth token on the host) and changes nothing when it fails" "$ok"

# The same origin in the forms remote_on_github reads: the apply must take the github.com path and not refuse the URL.
for url in "https://www.GitHub.com/acme/widget.git" "http://github.com/acme/widget" "git://github.com/acme/widget.git" "git@GitHub.com:acme/widget.git"; do
  rm -f "$calls"
  git -C "$hub" remote set-url origin "$url"
  rc=0
  out="$(run_release "$hub" --apply)" || rc=$?
  ok=no
  if [[ "$rc" -ne 0 && "$out" != *"not on github.com"* && "$out" != *"not a github.com repository"* \
    && "$before_hub" == "$(snapshot "$hub")" ]] && calls_hold 'gh auth token'; then ok=yes; fi
  case_result "a github.com origin written as ${url}: apply starts with the token request and the URL is not refused" "$ok"
done

rm -f "$calls"
orphan="${work}/none"
plain_repo "$orphan"
before_none="$(snapshot "$orphan")"

rc=0
out="$(run_release "$orphan" --dry-run)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == *"v1.1.0"* && "$out" != *"not on github.com"* ]]; then ok=yes; fi
case_result "no origin: the dry run has no origin line" "$ok"

rc=0
out="$(run_release "$orphan" --apply)" || rc=$?
ok=no
if [[ "$rc" -ne 0 && "$out" == *"no remote origin"* && "$before_none" == "$(snapshot "$orphan")" ]] && no_calls; then ok=yes; fi
case_result "no origin: apply refuses before any token request or change" "$ok"

if [[ "$failed" -ne 0 ]]; then
  if [[ -s "$calls" ]]; then
    cat "$calls"
  fi
  exit 1
fi
exit 0
