#!/usr/bin/env bash
# Purpose: Check app git merge on a throwaway repository whose origin is a local bare repository that stands for a host
#          that is not github.com: the dry run, the refusals, the apply with --no-ff and the host push, a conflict, a
#          rejected push and its rerun.
# Usage: bash tests/git-merge/run.sh
# Arguments: none; BU_ROOT must be set (the framework shell sets it)
# Needs: git, docker (the merge runs in the tool image), node_modules of the plugin (commitlint)
# Output: one line per case, ok or FAIL
# Exit codes: 0 all cases hold, 1 a case failed
# Not covered: a push over SSH to a real host
set -euo pipefail
# The framework takes an exported PROJECT_ROOT before the working directory; the throwaway repository is the working directory.
unset PROJECT_ROOT AOS_ROOT SESSION_DIR AOS_TIER_CHAIN GH_TOKEN GITHUB_TOKEN
# Neither the global git config nor a real token service of the developer is reachable.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export TOKEN_SERVICE_URL=http://127.0.0.1:9

root="$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd -P)"
export PLUGIN_ROOT="$root"
export PLUGIN_LIB="${PLUGIN_ROOT}/bin/lib"
merge="${root}/bin/modules/git/merge.sh"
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

# gh and curl on the host path only log their call; a merge that asks GitHub or a token service from the host leaves a
# line in the log.
stubs="${work}/stubs"
calls="${work}/calls.log"
mkdir "$stubs"
for tool in gh curl; do
  printf '#!/bin/sh\necho "%s $*" >> "%s"\nexit 1\n' "$tool" "$calls" > "${stubs}/${tool}"
  chmod +x "${stubs}/${tool}"
done
export PATH="${stubs}:${PATH}"

no_calls() { [[ ! -s "$calls" ]]; }

repo="${work}/r"
bare="${work}/origin.git"
other="${work}/other"
flag="${work}/reject"
url_other="git@git.example.test:team/widget.git"

# A commit on the host without the hooks of the repository.
host_commit() {
  git -C "$1" -c core.hooksPath=/dev/null commit -q "${@:2}"
}

run_merge() {
  (cd "$repo" && env GIT_WORKFLOW_MAIN_BRANCH=master bash "$merge" "$@" 2>&1)
}

snapshot() {
  printf '%s|%s|%s|%s' "$(git -C "$repo" rev-parse HEAD)" "$(git -C "$repo" branch --format='%(refname:short) %(objectname)' | tr '\n' ' ')" \
    "$(git -C "$repo" status --porcelain)" "$(git -C "$bare" rev-parse master)"
}

# A bare origin whose pre-receive hook rejects every pushed ref while the flag file exists.
git init -q --bare -b master "$bare"
printf '#!/bin/sh\nif [ -e "%s" ]; then\n  echo "rejected by the hook of the test" >&2\n  exit 1\nfi\nexit 0\n' "$flag" > "${bare}/hooks/pre-receive"
chmod +x "${bare}/hooks/pre-receive"

git init -q -b master "$repo"
git -C "$repo" config user.name "Test Developer"
git -C "$repo" config user.email dev@example.test
mkdir "${repo}/.agentic-os"
printf 'components:\n  - name: widget\n    paths: ["."]\n    version: none\n    checks: ["test -f f"]\n' > "${repo}/components.yaml"
echo 0 > "${repo}/f"
git -C "$repo" add -A
host_commit "$repo" -m "chore: init"
git -C "$repo" remote add origin "$bare"
git -C "$repo" -c core.hooksPath=/dev/null push -q origin master

git -C "$repo" switch -q -c feat/add-login
echo 1 > "${repo}/login"
git -C "$repo" add login
host_commit "$repo" -m "feat: add the login form"
echo 2 >> "${repo}/login"
host_commit "$repo" -a -m "fix: keep the login field"

# ---------------------------------------------------------------------------------------------------------------
# Dry run
# ---------------------------------------------------------------------------------------------------------------
before="$(snapshot)"
rc=0
out="$(run_merge --dry-run)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == *"merge feat/add-login"* && "$out" == *"chore: merge feat/add-login"* \
  && "$out" == *"- feat: add the login form"*"- fix: keep the login field"* && "$out" == *"origin is not on github.com"* ]]; then ok=yes; fi
case_result "the dry run names the branch, the default subject, the commits oldest first and the origin" "$ok"

ok=no
if [[ "$before" == "$(snapshot)" ]] && no_calls; then ok=yes; fi
case_result "the dry run changes no branch, no file and no origin ref, and calls neither gh nor curl" "$ok"

# ---------------------------------------------------------------------------------------------------------------
# Refusals: each one leaves the repository as it found it
# ---------------------------------------------------------------------------------------------------------------
refused() {
  local label="$1" want_rc="$2" want_text="$3"
  shift 3
  local rc=0 out ok=no
  before="$(snapshot)"
  out="$(run_merge "$@")" || rc=$?
  if [[ "$rc" -eq "$want_rc" && "$out" == *"$want_text"* && "$before" == "$(snapshot)" ]]; then ok=yes; fi
  case_result "$label" "$ok"
}

refused "neither --dry-run nor --apply is a usage error" 2 "give exactly one of --dry-run and --apply"
refused "both --dry-run and --apply is a usage error" 2 "give exactly one of --dry-run and --apply" --dry-run --apply
refused "a feat subject is refused: the commits of the branch count already" 2 "releases or breaks" --dry-run --message "feat: merge the login"
refused "a fix subject with a scope is refused" 2 "releases or breaks" --dry-run --message "fix(web): merge the login"
refused "a breaking subject of another type is refused" 2 "releases or breaks" --dry-run --message "chore!: merge the login"
refused "a subject with a BREAKING CHANGE footer is refused" 2 "releases or breaks" --dry-run --message $'chore: merge the login\n\nBREAKING CHANGE: drops the login'
refused "a subject that commitlint refuses is refused" 3 "did not pass commitlint" --dry-run --message "merged the login"

echo dirty >> "${repo}/login"
refused "a dirty working tree is refused" 1 "uncommitted changes" --dry-run
git -C "$repo" checkout -q -- login

git -C "$repo" remote set-url origin "https://www.GitHub.com/acme/widget.git"
refused "a github.com origin is refused and points at app git pr" 3 "app git pr" --dry-run
git -C "$repo" remote set-url origin "$bare"

git -C "$repo" remote remove origin
refused "no origin is refused with exit 4" 4 "no remote origin" --dry-run
git -C "$repo" remote add origin "$bare"

printf 'components:\n  - name: widget\n    paths: ["."]\n    version: none\n    checks: ["false"]\n' > "${repo}/components.yaml"
host_commit "$repo" -a -m "chore: declare a failing check"
refused "a red minimum check is refused" 1 "minimum check is red" --dry-run
git -C "$repo" reset -q --hard HEAD~1

git -C "$repo" switch -q master
refused "the main branch is refused" 1 "the current branch is master" --dry-run

git -C "$repo" switch -q -c feat/empty
refused "a branch without a commit the main branch lacks is refused" 1 "has no commit that master lacks" --dry-run
git -C "$repo" switch -q feat/add-login
git -C "$repo" branch -q -D feat/empty

# Another clone pushes to origin, so local master differs from origin/master.
git clone -q "$bare" "$other"
git -C "$other" config user.name Other
git -C "$other" config user.email other@example.test
echo 9 > "${other}/other"
git -C "$other" add other
host_commit "$other" -m "chore: add a file from another clone"
git -C "$other" push -q origin master
refused "a main branch that differs from origin is refused with the command to update it" 1 "git merge --ff-only origin/master" --dry-run
git -C "$repo" fetch -q origin
git -C "$repo" branch -q -f master origin/master

# ---------------------------------------------------------------------------------------------------------------
# Apply: --no-ff, the host push, the deleted branch, no hook
# ---------------------------------------------------------------------------------------------------------------
printf '#!/bin/sh\ntouch "%s/hook-ran"\nexit 1\n' "$work" > "${repo}/.git/hooks/pre-merge-commit"
cp "${repo}/.git/hooks/pre-merge-commit" "${repo}/.git/hooks/commit-msg"
cp "${repo}/.git/hooks/pre-merge-commit" "${repo}/.git/hooks/pre-push"
chmod +x "${repo}/.git/hooks/pre-merge-commit" "${repo}/.git/hooks/commit-msg" "${repo}/.git/hooks/pre-push"

old_master="$(git -C "$repo" rev-parse master)"
branch_tip="$(git -C "$repo" rev-parse feat/add-login)"
rc=0
out="$(run_merge --apply --message "chore(widget): merge feat/add-login")" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == *"feat/add-login into master"* && "$out" == *"push"* ]]; then ok=yes; fi
case_result "apply exits 0 and names the merge and the push" "$ok"

ok=no
if [[ "$(git -C "$repo" log -1 --format=%s master)" == "chore(widget): merge feat/add-login" \
  && "$(git -C "$repo" rev-parse master^1)" == "$old_master" && "$(git -C "$repo" rev-parse master^2)" == "$branch_tip" ]]; then ok=yes; fi
case_result "master got a merge commit: the old master and the branch tip are its parents" "$ok"

ok=no
if [[ "$(git -C "$bare" rev-parse master)" == "$(git -C "$repo" rev-parse master)" ]]; then ok=yes; fi
case_result "the main branch was pushed to origin from the host" "$ok"

ok=no
if ! git -C "$bare" rev-parse --verify --quiet refs/heads/feat/add-login >/dev/null \
  && ! git -C "$repo" rev-parse --verify --quiet refs/heads/feat/add-login >/dev/null \
  && [[ "$(git -C "$repo" branch --show-current)" == "master" ]]; then ok=yes; fi
case_result "the branch is not pushed, the merged local branch is deleted and the checkout is on master" "$ok"

ok=no
if [[ ! -e "${work}/hook-ran" ]] && no_calls; then ok=yes; fi
case_result "no hook of the repository ran and neither gh nor curl was called" "$ok"

# ---------------------------------------------------------------------------------------------------------------
# A rejected push leaves the merge on the main branch; the next apply pushes it
# ---------------------------------------------------------------------------------------------------------------
second_base="$(git -C "$repo" rev-parse master)"
git -C "$repo" switch -q -c feat/second
echo 3 > "${repo}/second"
git -C "$repo" add second
host_commit "$repo" -m "feat: add the second file"
second_tip="$(git -C "$repo" rev-parse HEAD)"
: > "$flag"
rc=0
out="$(run_merge --apply)" || rc=$?
ok=no
if [[ "$rc" -ne 0 && "$out" == *"the push to origin failed"* && "$out" == *"run apply again from feat/second"* \
  && "$(git -C "$repo" log -1 --format=%s master)" == "chore: merge feat/second" \
  && "$(git -C "$repo" rev-parse master^1)" == "$second_base" && "$(git -C "$repo" rev-parse master^2)" == "$second_tip" \
  && "$(git -C "$repo" branch --show-current)" == "feat/second" \
  && "$(git -C "$bare" rev-parse master)" != "$(git -C "$repo" rev-parse master)" ]]; then ok=yes; fi
case_result "a rejected push fails with one line, keeps the merge on master with the default subject and returns to the branch" "$ok"

rc=0
out="$(run_merge --dry-run)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$out" == *"feat/second is merged into master: apply pushes master"* ]]; then ok=yes; fi
case_result "the dry run after it reports the merge as pending" "$ok"

rm -f "$flag"
count="$(git -C "$repo" rev-list --count master)"
rc=0
out="$(run_merge --apply)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$(git -C "$repo" rev-list --count master)" -eq "$count" \
  && "$(git -C "$bare" rev-parse master)" == "$(git -C "$repo" rev-parse master)" \
  && "$(git -C "$repo" branch --show-current)" == "master" && "$out" != *"merge — feat"* ]] \
  && ! git -C "$repo" rev-parse --verify --quiet refs/heads/feat/second >/dev/null && no_calls; then ok=yes; fi
case_result "the next apply pushes the pending merge, makes no second merge commit and deletes the branch" "$ok"

# ---------------------------------------------------------------------------------------------------------------
# The pending state is narrow: a main branch ahead of origin with a new commit on the branch, and a diverged one, are
# refused
# ---------------------------------------------------------------------------------------------------------------
git -C "$repo" switch -q -c feat/third
echo 4 > "${repo}/third"
git -C "$repo" add third
host_commit "$repo" -m "docs: add the third file"
: > "$flag"
run_merge --apply >/dev/null || true
echo 5 >> "${repo}/third"
host_commit "$repo" -a -m "docs: extend the third file"
refused "a main branch ahead of origin with a new commit on the branch is refused with the advice to push it" 1 "has commits that origin/master lacks" --dry-run

rm -f "$flag"
git -C "$other" fetch -q origin
git -C "$other" reset -q --hard origin/master
echo 6 > "${other}/sixth"
git -C "$other" add sixth
host_commit "$other" -m "chore: add another file from another clone"
git -C "$other" push -q origin master
refused "a main branch that diverged from origin is refused with the advice to merge origin" 1 "git merge origin/master" --dry-run

git -C "$repo" switch -q master
git -C "$repo" fetch -q origin
git -C "$repo" reset -q --hard origin/master
git -C "$repo" branch -q -D feat/third

# ---------------------------------------------------------------------------------------------------------------
# A branch with an upstream that is behind its tip is deleted all the same: the merge is proved, not the upstream
# ---------------------------------------------------------------------------------------------------------------
git -C "$repo" switch -q -c feat/fourth
echo 7 > "${repo}/fourth"
git -C "$repo" add fourth
host_commit "$repo" -m "docs: add the fourth file"
git -C "$repo" -c core.hooksPath=/dev/null push -q -u origin feat/fourth
echo 8 >> "${repo}/fourth"
host_commit "$repo" -a -m "docs: extend the fourth file"
rc=0
out="$(run_merge --apply)" || rc=$?
ok=no
if [[ "$rc" -eq 0 && "$(git -C "$bare" rev-parse master)" == "$(git -C "$repo" rev-parse master)" \
  && "$(git -C "$repo" branch --show-current)" == "master" ]] \
  && ! git -C "$repo" rev-parse --verify --quiet refs/heads/feat/fourth >/dev/null \
  && git -C "$bare" rev-parse --verify --quiet refs/heads/feat/fourth >/dev/null; then ok=yes; fi
case_result "a branch whose upstream is behind its tip is merged, pushed and deleted, and its copy on origin stays" "$ok"

# ---------------------------------------------------------------------------------------------------------------
# A conflict changes nothing
# ---------------------------------------------------------------------------------------------------------------
git -C "$repo" switch -q -c feat/conflict
echo branch > "${repo}/f"
host_commit "$repo" -a -m "feat: change f on the branch"
git -C "$repo" switch -q master
echo master > "${repo}/f"
host_commit "$repo" -a -m "chore: change f on master"
git -C "$repo" -c core.hooksPath=/dev/null push -q origin master
git -C "$repo" switch -q feat/conflict
before="$(snapshot)"
rc=0
out="$(run_merge --apply)" || rc=$?
ok=no
if [[ "$rc" -ne 0 && "$out" == *"without conflicts, nothing was changed"* && "$before" == "$(snapshot)" \
  && "$(git -C "$repo" branch --show-current)" == "feat/conflict" ]] && no_calls; then ok=yes; fi
case_result "a conflict aborts the merge: master, the branch, the tree and origin stay as they were" "$ok"

if [[ "$failed" -ne 0 ]]; then
  if [[ -s "$calls" ]]; then
    cat "$calls"
  fi
  exit 1
fi
exit 0
