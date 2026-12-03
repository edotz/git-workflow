#!/usr/bin/env bash
# Git Merge - merge the current branch into the main branch with --no-ff and push the main branch from the host
# Usage: app git merge (--dry-run | --apply) [--message <text>]
# Settings: GIT_WORKFLOW_MAIN_BRANCH (default: master)
# For an origin that is not on github.com, where no pull request exists; a github.com origin is refused and merges
# through app git pr. The apply writes one merge commit with the identity of the developer and without the hooks of
# the repository, pushes the main branch with the git of the host and the credentials of the developer, and deletes the
# merged local branch. Pushing the branch itself and deleting it on origin stay with the developer. The subject of the
# merge commit is conventional and its type neither releases nor breaks: the commits of the branch already count for the
# version and the changelog.
# Refuses the main branch, a github.com origin, no origin, a dirty tree, a main branch that differs from origin, a red
# minimum check and a subject that lint-commit refuses (a dry run too). The dry run fetches the main branch of origin.
set -euo pipefail

source "${BU_ROOT}/lib/core.sh"
source "${BU_LIB}/cli.sh"
source "${BU_LIB}/git.sh"
source "${PLUGIN_LIB}/tool.sh"
source "${PLUGIN_LIB}/component.sh"
source "${PLUGIN_LIB}/check.sh"
source "${PLUGIN_LIB}/remote.sh"

cli_set_spec \
  name        "${MODULE_NAME:-merge}" \
  description "${MODULE_DESCRIPTION:-Merge the current branch into the main branch with --no-ff and push the main branch.}" \
  version     "${MODULE_VERSION:-1.0.0}"

cli_add_flag   "dry-run" "n" "Print the branch, the subject of the merge commit and the commits that join the main branch; change nothing"
cli_add_flag   "apply"   "a" "Merge the branch with --no-ff, push the main branch from this machine and delete the merged local branch"
cli_add_option "message" "m" "Subject of the merge commit (default: chore: merge <branch>); the types feat, fix and perf and a breaking change are refused" ""

# A subject whose type makes a release, or that marks a breaking change (git_is_breaking_change), would list the commits
# of the branch a second time.
readonly _MERGE_RELEASING_RE='^(feat|fix|perf)(\([^)]*\))?!?:'

_MERGE_ID=()
_MERGE_SUBJECT=""
_MERGE_COUNT=0
_MERGE_LOG=""
_MERGE_PENDING="no"
_MERGE_MSGFILE=""

# ============================================
# Private Helpers
# ============================================

# Remove the file the subject is linted from.
_merge_cleanup() {
  if [[ -n "$_MERGE_MSGFILE" ]]; then
    rm -f "$_MERGE_MSGFILE"
    _MERGE_MSGFILE=""
  fi
  return 0
}

# Fetch the main branch of origin with the git of the host and decide the state of the main branch: equal to origin,
# or ahead of it with the branch already merged (pending: only the push is left, the case after a rejected push).
# Args: $1 - main branch  $2 - branch
# Sets: _MERGE_PENDING to yes or no
_merge_sync() {
  local main_branch="$1" branch="$2" local_sha origin_sha
  if ! remote_fetch origin "+refs/heads/${main_branch}:refs/remotes/origin/${main_branch}"; then
    die "merge: git cannot fetch ${main_branch} from origin, nothing was changed"
  fi
  local_sha="$(tool_run git rev-parse --verify --quiet "refs/heads/${main_branch}" </dev/null)" \
    || die_with "$BU_EXIT_NOT_FOUND" "merge: the branch ${main_branch} does not exist"
  origin_sha="$(tool_run git rev-parse --verify --quiet "refs/remotes/origin/${main_branch}" </dev/null)" \
    || die_with "$BU_EXIT_NOT_FOUND" "merge: origin has no branch ${main_branch}"
  if [[ "$local_sha" == "$origin_sha" ]]; then
    return 0
  fi
  if tool_run git merge-base --is-ancestor "refs/remotes/origin/${main_branch}" "refs/heads/${main_branch}" </dev/null \
    && tool_run git merge-base --is-ancestor "refs/heads/${branch}" "refs/heads/${main_branch}" </dev/null; then
    _MERGE_PENDING="yes"
    return 0
  fi
  if tool_run git merge-base --is-ancestor "refs/heads/${main_branch}" "refs/remotes/origin/${main_branch}" </dev/null; then
    die "merge: local ${main_branch} is behind origin/${main_branch}. Run: git switch ${main_branch} && git merge --ff-only origin/${main_branch}, then switch back to ${branch}"
  fi
  die "merge: local ${main_branch} has commits that origin/${main_branch} lacks and a rerun cannot push them with ${branch}. Run: git switch ${main_branch}, git merge origin/${main_branch} when origin moved, git push origin ${main_branch}, then switch back to ${branch} and run the command again"
}

# Set _MERGE_COUNT and _MERGE_LOG (the subjects, oldest first) from the commits of the branch that the main branch lacks.
# Args: $1 - main branch  $2 - branch
_merge_text() {
  local main_branch="$1" branch="$2" subjects i
  local -a lines
  if ! subjects="$(git_get_commit_messages "${main_branch}..HEAD")"; then
    die_with "$BU_EXIT_NOT_FOUND" "merge: git cannot list the commits of ${main_branch}..HEAD, is the branch ${main_branch} there?"
  fi
  if [[ -z "$subjects" ]]; then
    die "merge: the branch ${branch} has no commit that ${main_branch} lacks"
  fi
  readarray -t lines <<< "$subjects"
  _MERGE_COUNT="${#lines[@]}"
  _MERGE_LOG=""
  i=$((${#lines[@]} - 1))
  while [[ "$i" -ge 0 ]]; do
    _MERGE_LOG+="- ${lines[$i]}"$'\n'
    i=$((i - 1))
  done
  _MERGE_LOG="${_MERGE_LOG%$'\n'}"
  return 0
}

# Set _MERGE_SUBJECT to the message given or the default, and refuse a subject that releases or breaks, or that
# lint-commit refuses.
# Args: $1 - branch  $2 - message: the --message value, empty for the default
_merge_subject() {
  local branch="$1" message="$2" reason
  _MERGE_SUBJECT="$message"
  if [[ -z "$_MERGE_SUBJECT" ]]; then
    _MERGE_SUBJECT="chore: merge ${branch}"
  fi
  # shellcheck disable=SC2310
  if [[ "$_MERGE_SUBJECT" =~ $_MERGE_RELEASING_RE ]] || git_is_breaking_change "$_MERGE_SUBJECT"; then
    die_with "$BU_EXIT_USAGE" "merge: the subject '${_MERGE_SUBJECT}' has a type that releases or breaks, the commits of the branch count already: use chore, docs, refactor or another type"
  fi
  register_cleanup _merge_cleanup
  _MERGE_MSGFILE="$(mktemp)"
  printf '%s\n' "$_MERGE_SUBJECT" > "$_MERGE_MSGFILE"
  if ! reason="$(bash "${PLUGIN_ROOT}/bin/modules/git/lint-commit.sh" "$_MERGE_MSGFILE" 2>&1)"; then
    logger_error "$reason"
    die_with "$BU_EXIT_CONFIG" "merge: the subject '${_MERGE_SUBJECT}' did not pass commitlint, see the reason above, nothing was changed"
  fi
  return 0
}

# Print what the apply would do.
# Args: $1 - main branch  $2 - branch
_merge_show() {
  local main_branch="$1" branch="$2"
  print_header "merge ${branch}"
  print_item info "into" "$main_branch"
  print_item info "remote" "origin is not on github.com: the push of ${main_branch} runs on this machine with your credentials"
  if [[ "$_MERGE_PENDING" == "yes" ]]; then
    print_item info "pending" "${branch} is merged into ${main_branch}: apply pushes ${main_branch} and deletes the branch"
    return 0
  fi
  print_item info "message" "$_MERGE_SUBJECT"
  print_item info "commits" "$_MERGE_COUNT"
  print_line "$_MERGE_LOG"
  return 0
}

# Merge, push and delete the branch. A conflict, a failed push and a failed delete each leave the state the next run
# reads: the conflict nothing, the failed push the merge on the main branch with the checkout back on the branch.
# Args: $1 - main branch  $2 - branch
_merge_apply() {
  local main_branch="$1" branch="$2" name email
  name="$(remote_identity name)"
  email="$(remote_identity email)"
  _MERGE_ID=(-c "user.name=${name}" -c "user.email=${email}")

  tool_run git switch --quiet "$main_branch" </dev/null || die "merge: git cannot switch to ${main_branch}, nothing was changed"
  if [[ "$_MERGE_PENDING" == "no" ]]; then
    if ! tool_run git "${_MERGE_ID[@]}" -c core.hooksPath=/dev/null merge --no-ff --quiet -m "$_MERGE_SUBJECT" "$branch" </dev/null; then
      tool_run git merge --abort </dev/null || true
      tool_run git switch --quiet "$branch" </dev/null
      die "merge: ${branch} does not merge into ${main_branch} without conflicts, nothing was changed: merge ${main_branch} into the branch, resolve the conflicts and run the command again"
    fi
    print_item ok "merge" "${branch} into ${main_branch}: ${_MERGE_SUBJECT}"
  fi

  if ! remote_push origin "refs/heads/${main_branch}:refs/heads/${main_branch}"; then
    tool_run git switch --quiet "$branch" </dev/null
    die "merge: the push to origin failed: ${main_branch} keeps the merge commit, fix the cause git printed above, then run apply again from ${branch}"
  fi
  print_item ok "push" "$main_branch"

  # --force: the branch is merged, proved by this run or by the pending check, but -d compares it with its upstream.
  tool_run git branch --delete --force --quiet "$branch" </dev/null \
    || die "merge: ${main_branch} is pushed and only the deletion of ${branch} is left: delete it yourself with git branch -D ${branch}"
  print_item ok "branch" "${branch} deleted here; delete it on origin yourself when it is there"
  return 0
}

# ============================================
# Main
# ============================================

main() {
  cli_parse "$@"

  local dry="no" apply="no" main_branch branch
  if cli_flag_is_set "dry-run"; then dry="yes"; fi
  if cli_flag_is_set "apply"; then apply="yes"; fi
  if [[ "$dry" == "$apply" ]]; then
    die_with "$BU_EXIT_USAGE" "merge: give exactly one of --dry-run and --apply"
  fi
  main_branch="${GIT_WORKFLOW_MAIN_BRANCH:-master}"

  git_ensure_repo
  cd "$PROJECT_ROOT"
  branch="$(git_get_current_branch)"
  if [[ -z "$branch" || "$branch" == "HEAD" ]]; then
    die "merge: HEAD is not on a branch"
  fi
  if [[ "$branch" == "$main_branch" ]]; then
    die "merge: the current branch is ${main_branch}, switch to the branch to merge"
  fi
  if ! remote_exists; then
    die_with "$BU_EXIT_NOT_FOUND" "merge: the repository has no remote origin"
  fi
  if remote_on_github; then
    die_with "$BU_EXIT_CONFIG" "merge: the remote origin is on github.com, merge the branch through a pull request with app git pr"
  fi
  if ! git_is_workdir_clean; then
    die "merge: the working tree has uncommitted changes, nothing was changed"
  fi

  tool_image_ensure
  _merge_sync "$main_branch" "$branch"
  component_load "${PROJECT_ROOT}/components.yaml"
  if ! check_minimum_all; then
    die "merge: the minimum check is red, nothing was changed"
  fi
  if [[ "$_MERGE_PENDING" == "no" ]]; then
    _merge_text "$main_branch" "$branch"
    _merge_subject "$branch" "$(cli_get_option "message")"
  fi

  if [[ "$dry" == "yes" ]]; then
    _merge_show "$main_branch" "$branch"
    return 0
  fi
  _merge_apply "$main_branch" "$branch"
  return 0
}

main "$@"
