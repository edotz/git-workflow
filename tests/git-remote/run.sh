#!/usr/bin/env bash
# Purpose: Check bin/lib/remote.sh on a throwaway repository: the URL forms and github.com classification, remote_exists, remote_push, the missing remote and both identity values.
# Usage: bash tests/git-remote/run.sh
# Arguments: none; BU_ROOT must be set (the framework shell sets it)
# Output: one line per case, ok or FAIL
# Exit codes: 0 all cases hold, 1 a case failed
set -euo pipefail
# The framework takes an exported PROJECT_ROOT before the working directory; the throwaway repository is the working directory.
unset PROJECT_ROOT AOS_ROOT SESSION_DIR AOS_TIER_CHAIN

root="$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd -P)"
export PLUGIN_ROOT="$root"
export PLUGIN_LIB="${PLUGIN_ROOT}/bin/lib"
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

repo="${work}/r"
git init -q -b master "$repo"
mkdir "${repo}/.agentic-os"

# Run one library function in the throwaway repository, with no global git config.
run_remote() {
  (
    cd "$repo"
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
    bash -c 'set -euo pipefail; source "${BU_ROOT}/lib/core.sh"; source "${PLUGIN_ROOT}/bin/lib/remote.sh"; "$@"' _ "$@" 2>&1
  )
}

check_slug() {
  local label="$1" url="$2" want="$3" rc=0 out ok=no
  git -C "$repo" remote remove origin 2>/dev/null || true
  git -C "$repo" remote add origin "$url"
  out="$(run_remote remote_slug)" || rc=$?
  if [[ "$rc" -eq 0 && "$out" == "$want" ]]; then ok=yes; fi
  case_result "$label" "$ok"
}

check_slug "the ssh form git@host:owner/name.git" "git@github.com:acme/widget.git" "acme/widget"
check_slug "the ssh form without .git" "git@github.com:acme/widget" "acme/widget"
check_slug "the https form with .git" "https://github.com/acme/widget.git" "acme/widget"
check_slug "the https form without .git" "https://github.com/acme/widget" "acme/widget"
check_slug "a query string is dropped" "https://github.com/acme/widget?x=1" "acme/widget"

check_github() {
  local label="$1" url="$2" want="$3" rc=0 ok=no
  git -C "$repo" remote remove origin 2>/dev/null || true
  git -C "$repo" remote add origin "$url"
  run_remote remote_on_github >/dev/null || rc=$?
  if [[ "$rc" -eq "$want" ]]; then ok=yes; fi
  case_result "$label" "$ok"
}

check_github "remote_on_github reads the https form of github.com" "https://github.com/acme/widget.git" 0
check_github "remote_on_github reads the https form with a user" "https://x-access-token@github.com/acme/widget.git" 0
check_github "remote_on_github reads the scp form" "git@github.com:acme/widget.git" 0
check_github "remote_on_github reads the ssh:// form" "ssh://git@github.com/acme/widget.git" 0
check_github "remote_on_github reads the http form" "http://github.com/acme/widget.git" 0
check_github "remote_on_github reads the git:// form" "git://github.com/acme/widget.git" 0
check_github "remote_on_github reads a leading www." "https://www.github.com/acme/widget" 0
check_github "remote_on_github reads the host in any letter case" "git@GitHub.com:acme/widget.git" 0
check_github "remote_on_github refuses an SSH alias of a host" "git@gh-work:acme/widget.git" 1
check_github "remote_on_github refuses another host" "https://gitlab.com/acme/widget.git" 1
check_github "remote_on_github refuses a host that only ends in github.com" "https://evilgithub.com/acme/widget.git" 1
check_github "remote_on_github refuses a host that starts with github.com" "https://github.com.example.org/acme/widget.git" 1
check_github "remote_on_github refuses a path" "${work}/not-a-slug" 1

git -C "$repo" remote remove origin
git -C "$repo" remote add origin "https://github.com/acme/widget.git"
git -C "$repo" remote add upstream "https://example.org/other/tool.git"
rc=0
out="$(run_remote remote_slug upstream)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == "other/tool" ]]; then ok=yes; fi
case_result "a named remote is read instead of origin" "$ok"

git -C "$repo" remote remove upstream
git -C "$repo" remote remove origin
rc=0
out="$(run_remote remote_slug)" || rc=$?
ok=no
if [[ "$rc" -eq 4 && "$out" == *"no remote origin"* ]]; then ok=yes; fi
case_result "a missing remote dies with exit 4 and a message" "$ok"

git -C "$repo" remote add origin "${work}/not-a-slug"
rc=0
out="$(run_remote remote_slug)" || rc=$?
ok=no
if [[ "$rc" -eq 3 && "$out" == *"has no owner/name"* ]]; then ok=yes; fi
case_result "a URL without owner/name dies with exit 3 and a message" "$ok"

rc=0
out="$(run_remote remote_identity name)" || rc=$?
ok=no
if [[ "$rc" -eq 3 && "$out" == *"user.name is not set"* ]]; then ok=yes; fi
case_result "an unset user.name dies naming the key" "$ok"

rc=0
out="$(run_remote remote_identity email)" || rc=$?
ok=no
if [[ "$rc" -eq 3 && "$out" == *"user.email is not set"* ]]; then ok=yes; fi
case_result "an unset user.email dies naming the key" "$ok"

git -C "$repo" config user.name "   "
rc=0
out="$(run_remote remote_identity name)" || rc=$?
ok=no
if [[ "$rc" -eq 3 && "$out" == *"user.name is not set"* ]]; then ok=yes; fi
case_result "a whitespace-only user.name counts as unset" "$ok"

git -C "$repo" config user.name "Jane Doe"
git -C "$repo" config user.email "jane@example.com"
rc=0
out="$(run_remote remote_identity name)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == "Jane Doe" ]]; then ok=yes; fi
case_result "remote_identity name gives user.name" "$ok"

rc=0
out="$(run_remote remote_identity email)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == "jane@example.com" ]]; then ok=yes; fi
case_result "remote_identity email gives user.email" "$ok"

rc=0
out="$(run_remote remote_identity phone)" || rc=$?
ok=no
if [[ "$rc" -eq 2 ]]; then ok=yes; fi
case_result "another identity key is a usage error" "$ok"

git -C "$repo" remote remove origin
git -C "$repo" remote add origin "https://git.example.test/team/widget.git"
rc=0
run_remote remote_exists >/dev/null || rc=$?
ok=no
if [[ "$rc" -eq 0 ]]; then ok=yes; fi
case_result "remote_exists is true for origin on a host that is not github.com" "$ok"

rc=0
run_remote remote_exists upstream >/dev/null || rc=$?
ok=no
if [[ "$rc" -eq 1 ]]; then ok=yes; fi
case_result "remote_exists is false for a remote the repository does not have" "$ok"

git -C "$repo" remote remove origin
rc=0
run_remote remote_exists >/dev/null || rc=$?
ok=no
if [[ "$rc" -eq 1 ]]; then ok=yes; fi
case_result "remote_exists is false when the repository has no origin" "$ok"

# remote_push runs the git of the host; a pre-push hook that leaves a marker and fails must not run.
pushrepo="${work}/p"
pushbare="${work}/p.git"
marker="${work}/pre-push-ran"
git init -q --bare -b master "$pushbare"
git init -q -b master "$pushrepo"
mkdir "${pushrepo}/.agentic-os"
git -C "$pushrepo" config user.name t
git -C "$pushrepo" config user.email t@example.com
git -C "$pushrepo" -c core.hooksPath=/dev/null commit -q --allow-empty -m "chore: init"
git -C "$pushrepo" tag v1.0.0
git -C "$pushrepo" remote add origin "$pushbare"
printf '#!/bin/sh\ntouch "%s"\nexit 1\n' "$marker" > "${pushrepo}/.git/hooks/pre-push"
chmod +x "${pushrepo}/.git/hooks/pre-push"

run_push() {
  (
    cd "$pushrepo"
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
    bash -c 'set -euo pipefail; source "${BU_ROOT}/lib/core.sh"; source "${PLUGIN_ROOT}/bin/lib/remote.sh"; "$@"' _ "$@"
  )
}

rc=0
out="$(run_push remote_push origin "HEAD:refs/heads/master" "refs/tags/v1.0.0" 2>/dev/null)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && -z "$out" \
  && "$(git -C "$pushbare" rev-parse refs/heads/master)" == "$(git -C "$pushrepo" rev-parse HEAD)" \
  && "$(git -C "$pushbare" rev-parse refs/tags/v1.0.0)" == "$(git -C "$pushrepo" rev-parse HEAD)" ]]; then ok=yes; fi
case_result "remote_push pushes the branch and the tag in one call and prints nothing on stdout" "$ok"

ok=no
if [[ ! -e "$marker" ]]; then ok=yes; fi
case_result "remote_push runs no hook of the repository" "$ok"

rc=0
out="$(run_push remote_push origin "refs/tags/missing" 2>/dev/null)" || rc=$?
ok=no
if [[ "$rc" -eq 1 && -z "$out" ]]; then ok=yes; fi
case_result "remote_push returns the status of git when the push fails" "$ok"

rc=0
out="$(run_push remote_push origin 2>&1)" || rc=$?
ok=no
if [[ "$rc" -eq 2 && "$out" == *"at least one refspec"* ]]; then ok=yes; fi
case_result "remote_push without a refspec is a usage error" "$ok"

rc=0
out="$(run_push remote_push 2>&1)" || rc=$?
ok=no
if [[ "$rc" -eq 2 && "$out" == *"a remote name"* ]]; then ok=yes; fi
case_result "remote_push without a remote is a usage error" "$ok"

# remote_fetch updates only the refs its refspecs name and prints nothing on stdout.
git -C "$pushrepo" -c core.hooksPath=/dev/null commit -q --allow-empty -m "chore: second"
git -C "$pushrepo" -c core.hooksPath=/dev/null push -q origin "HEAD:refs/heads/master"
git -C "$pushrepo" -c core.hooksPath=/dev/null push -q origin "HEAD:refs/heads/side"
git -C "$pushrepo" update-ref -d refs/remotes/origin/master
git -C "$pushrepo" update-ref -d refs/remotes/origin/side
rc=0
out="$(run_push remote_fetch origin "+refs/heads/master:refs/remotes/origin/master" 2>/dev/null)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && -z "$out" \
  && "$(git -C "$pushrepo" rev-parse refs/remotes/origin/master)" == "$(git -C "$pushbare" rev-parse master)" ]] \
  && ! git -C "$pushrepo" rev-parse --verify --quiet refs/remotes/origin/side >/dev/null; then ok=yes; fi
case_result "remote_fetch updates the ref its refspec names only and prints nothing on stdout" "$ok"

rc=0
out="$(run_push remote_fetch origin "+refs/heads/missing:refs/remotes/origin/missing" 2>/dev/null)" || rc=$?
ok=no
if [[ "$rc" -ne 0 && "$rc" -ne 2 && -z "$out" ]]; then ok=yes; fi
case_result "remote_fetch returns the status of git when the ref is missing" "$ok"

rc=0
out="$(run_push remote_fetch origin 2>&1)" || rc=$?
ok=no
if [[ "$rc" -eq 2 && "$out" == *"at least one refspec"* ]]; then ok=yes; fi
case_result "remote_fetch without a refspec is a usage error" "$ok"

rc=0
out="$(run_push remote_fetch 2>&1)" || rc=$?
ok=no
if [[ "$rc" -eq 2 && "$out" == *"a remote name"* ]]; then ok=yes; fi
case_result "remote_fetch without a remote is a usage error" "$ok"

if [[ "$failed" -ne 0 ]]; then
  exit 1
fi
exit 0
