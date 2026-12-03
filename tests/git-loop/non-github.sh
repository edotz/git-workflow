#!/usr/bin/env bash
# Purpose: Check that app git start, commit and check work in a repository whose origin is not on github.com, with
#          the remote-tracking refs fetched and without them, and that none of them asks gh, curl or a token.
# Usage: bash tests/git-loop/non-github.sh
# Arguments: none; BU_ROOT must be set (the framework shell sets it)
# Needs: git, docker (start, commit and check run in the tool image), node_modules of the plugin (commitlint)
# Output: one line per case, ok or FAIL
# Exit codes: 0 all cases hold, 1 a case failed
set -euo pipefail
# The framework takes an exported PROJECT_ROOT before the working directory; the throwaway repository is the working directory.
unset PROJECT_ROOT AOS_ROOT SESSION_DIR AOS_TIER_CHAIN GH_TOKEN GITHUB_TOKEN
# Neither the global git config nor a real token service of the developer is reachable.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export TOKEN_SERVICE_URL=http://127.0.0.1:9

root="$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd -P)"
export PLUGIN_ROOT="$root"
export PLUGIN_LIB="${PLUGIN_ROOT}/bin/lib"
start="${root}/bin/modules/git/start.sh"
commit="${root}/bin/modules/git/commit.sh"
check="${root}/bin/modules/git/check.sh"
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

# gh and curl on the host path only log their call: a command of the loop that asks the token service or GitHub
# leaves a line in the log. The tool image runs its own tools and does not see these stubs.
stubs="${work}/stubs"
calls="${work}/calls.log"
mkdir "$stubs"
for tool in gh curl; do
  printf '#!/bin/sh\necho "%s $*" >> "%s"\nexit 1\n' "$tool" "$calls" > "${stubs}/${tool}"
  chmod +x "${stubs}/${tool}"
done
export PATH="${stubs}:${PATH}"

non_github_url="git@git.example.test:team/widget.git"

# Make a repository of one component with a commit and the origin of a non-GitHub host.
# Args: $1 - directory  $2 - fetched or unfetched
# A fetched repository got its remote-tracking refs from a local bare repository before the URL was set to the
# host; an unfetched one has the URL and no remote-tracking ref.
make_repo() {
  local dir="$1" mode="$2" bare="${work}/bare-${2}.git"
  git init -q -b master "$dir"
  git -C "$dir" config user.name "Test Developer"
  git -C "$dir" config user.email "dev@example.test"
  git -C "$dir" config core.hooksPath /dev/null
  mkdir "${dir}/.agentic-os"
  printf 'components:\n  - name: widget\n    paths: ["."]\n    version: none\n    checks: ["test -f f"]\n' > "${dir}/components.yaml"
  echo 0 > "${dir}/f"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "chore: init"
  if [[ "$mode" == "fetched" ]]; then
    git init -q --bare -b master "$bare"
    git -C "$dir" remote add origin "$bare"
    git -C "$dir" push -q origin master
    git -C "$dir" fetch -q origin
    git -C "$dir" remote set-url origin "$non_github_url"
  else
    git -C "$dir" remote add origin "$non_github_url"
  fi
  return 0
}

run_in() {
  local dir="$1"
  shift
  (cd "$dir" && env GIT_WORKFLOW_MAIN_BRANCH=master "$@" 2>&1)
}

origin_is_non_github() {
  (cd "$1" && bash -c 'source "${BU_ROOT}/lib/core.sh"; source "${PLUGIN_ROOT}/bin/lib/remote.sh"; remote_exists && ! remote_on_github') >/dev/null 2>&1
}

# The three commands of the loop in one repository.
# Args: $1 - directory  $2 - fetched or unfetched
prove_loop() {
  local dir="$1" mode="$2" rc out ok before

  ok=no
  if origin_is_non_github "$dir"; then ok=yes; fi
  case_result "${mode}: the plugin classifies the origin ${non_github_url} as an origin that is not on github.com" "$ok"

  rc=0
  out="$(run_in "$dir" bash "$start" feat good-one)" || rc=$?
  ok=no
  if [[ "$rc" -eq 0 && "$(git -C "$dir" rev-parse --abbrev-ref HEAD)" == "feat/good-one" \
    && "$(git -C "$dir" rev-parse HEAD)" == "$(git -C "$dir" rev-parse master)" ]]; then ok=yes; fi
  case_result "${mode}: start makes the branch at the head of master with no GitHub remote" "$ok"

  echo 1 > "${dir}/f"
  before="$(git -C "$dir" rev-list --count HEAD)"
  rc=0
  out="$(run_in "$dir" bash "$commit" --message "feat(widget): change the f file" --yes f </dev/null)" || rc=$?
  ok=no
  if [[ "$rc" -eq 0 && "$(git -C "$dir" rev-list --count HEAD)" -eq $((before + 1)) \
    && "$(git -C "$dir" log -1 --format=%s)" == "feat(widget): change the f file" \
    && "$(git -C "$dir" log -1 --format=%an)" == "Test Developer" ]]; then ok=yes; fi
  case_result "${mode}: commit still works with a non-GitHub origin set: it needs the identity of the developer and no remote (a regression guard, it does not read the origin)" "$ok"

  rc=0
  out="$(run_in "$dir" bash "$check" </dev/null)" || rc=$?
  ok=no
  if [[ "$rc" -eq 0 && "$out" == *"widget: ok"* ]]; then ok=yes; fi
  case_result "${mode}: check still works with a non-GitHub origin set: the declared check and the commit lint need no remote (a regression guard, it does not read the origin)" "$ok"

  git -C "$dir" commit -q --allow-empty -m "not conventional"
  rc=0
  out="$(run_in "$dir" bash "$check" </dev/null)" || rc=$?
  ok=no
  if [[ "$rc" -ne 0 && "$out" == *"widget: failed"* ]]; then ok=yes; fi
  case_result "${mode}: check still turns red for a commit that is not conventional with a non-GitHub origin set" "$ok"
  git -C "$dir" reset -q --hard HEAD~1
  return 0
}

fetched="${work}/fetched"
unfetched="${work}/unfetched"
make_repo "$fetched" fetched
make_repo "$unfetched" unfetched

prove_loop "$fetched" fetched
prove_loop "$unfetched" unfetched

# The remote-tracking refs of a non-GitHub origin are read, so a fetched origin changes what start decides.
git -C "$fetched" switch -q master
git -C "$fetched" update-ref refs/remotes/origin/fix/only-remote master
rc=0
out="$(run_in "$fetched" bash "$start" fix only-remote)" || rc=$?
ok=no
if [[ "$rc" -eq 1 && "$out" == *"exists on origin"* ]] \
  && ! git -C "$fetched" rev-parse --verify --quiet refs/heads/fix/only-remote >/dev/null; then ok=yes; fi
case_result "fetched: start refuses a branch that exists on the non-GitHub origin and makes none" "$ok"

git -C "$fetched" commit -q --allow-empty -m "chore: only local"
rc=0
out="$(run_in "$fetched" bash "$start" fix behind-origin)" || rc=$?
ok=no
if [[ "$rc" -eq 1 && "$out" == *"not in sync"* ]] \
  && ! git -C "$fetched" rev-parse --verify --quiet refs/heads/fix/behind-origin >/dev/null; then ok=yes; fi
case_result "fetched: start refuses a master that differs from origin/master of the non-GitHub origin" "$ok"

# An unfetched origin gives no ref to compare: start warns and goes on instead of asking a host it cannot reach.
git -C "$unfetched" switch -q master
rc=0
out="$(run_in "$unfetched" bash "$start" fix no-refs)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == *"Cannot verify origin/master"* \
  && "$(git -C "$unfetched" rev-parse --abbrev-ref HEAD)" == "fix/no-refs" ]]; then ok=yes; fi
case_result "unfetched: start warns that origin/master cannot be verified and makes the branch" "$ok"

ok=no
if [[ ! -s "$calls" ]]; then ok=yes; fi
case_result "no host gh or curl call during start, commit and check (a gh in the tool image is not seen)" "$ok"
if [[ -s "$calls" ]]; then
  cat "$calls"
fi

if [[ "$failed" -ne 0 ]]; then
  exit 1
fi
exit 0
