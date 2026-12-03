#!/bin/bash
# Remote Utility Library
# Requires: core.sh, git.sh, git
# Provides: remote_slug, remote_exists, remote_on_github, remote_identity: the repository slug of a remote, whether it
#           exists, whether it lives on github.com, and the developer identity, all read from the local git
#           configuration only; no token and no tool image.
#           remote_push, remote_fetch: push and fetch refspecs with the git of the host and the credentials of the
#           developer.

# Guard against multiple sourcing
if [[ -n "${BU_STATE_REMOTE:-}" ]]; then return 0; fi
BU_STATE_REMOTE=1

# Load core library (handles bootstrap initialization)
source "${BU_LIB:-${BASH_SOURCE[0]%/*}}/core.sh"
source "${BU_LIB}/git.sh"

# ============================================
# Remote Functions
# ============================================

# Print the owner/name of a remote. The ssh form git@host:owner/name(.git), the ssh:// form and the https form
# https://host/owner/name(.git) are read; a trailing slash is ignored. The host is not checked.
# Args:
#   $1 - remote name, optional (default origin)
# Returns: owner/name on stdout
# Exits: 4 when the repository has no such remote, 3 when its URL has no owner/name
# Example: slug="$(remote_slug)"
remote_slug() {
  local remote="${1:-origin}" url path
  git_ensure_repo
  url="$(git remote get-url "$remote" 2>/dev/null)" || die_with "$BU_EXIT_NOT_FOUND" "remote: the repository has no remote ${remote}"
  logger_debug "remote: ${remote} is ${url}"

  if [[ "$url" == *://* ]]; then
    path="${url#*://}"
    if [[ "$path" != */* ]]; then
      die_with "$BU_EXIT_CONFIG" "remote: the URL ${url} of the remote ${remote} has no owner/name"
    fi
    path="${path#*/}"
  elif [[ "$url" == *:* ]]; then
    path="${url#*:}"
  else
    die_with "$BU_EXIT_CONFIG" "remote: the URL ${url} of the remote ${remote} has no owner/name"
  fi

  path="${path%%[?#]*}"
  path="${path#/}"
  path="${path%/}"
  path="${path%.git}"
  if [[ ! "$path" =~ ^[^/[:space:]]+/[^/[:space:]]+$ ]]; then
    die_with "$BU_EXIT_CONFIG" "remote: the URL ${url} of the remote ${remote} has no owner/name"
  fi
  echo "$path" # out:return
  return 0
}

# Tell whether a remote exists.
# Args:
#   $1 - remote name, optional (default origin)
# Returns: 0 when the repository has the remote, 1 otherwise
# Example: if remote_exists; then ...
remote_exists() {
  if git remote get-url "${1:-origin}" >/dev/null 2>&1; then
    return 0
  fi
  return 1
}

# Tell whether a remote lives on github.com. The https, http, ssh://, git:// and scp forms are read, the host in any
# letter case and with a leading www.; any other host, GitHub Enterprise and an SSH alias included, is not github.com.
# Args:
#   $1 - remote name, optional (default origin)
# Returns: 0 when the URL of the remote is on github.com, 1 otherwise or when the remote does not exist
# Example: if remote_on_github; then ...
remote_on_github() {
  local remote="${1:-origin}" url
  url="$(git remote get-url "$remote" 2>/dev/null)" || return 1
  [[ "${url,,}" =~ ^((https?|ssh|git)://([^@/]+@)?|[^@/:]+@)(www\.)?github\.com[:/] ]]
}

# Print the identity of the developer: the value of git config user.name or user.email.
# Args:
#   $1 - which value: name or email
# Returns: the value on stdout
# Exits: 2 for another argument, 3 naming the key when it is unset or empty
# Example: email="$(remote_identity email)"
remote_identity() {
  local which="${1:-}" value
  if [[ "$which" != "name" && "$which" != "email" ]]; then
    die_with "$BU_EXIT_USAGE" "remote_identity: name or email required, got '${which}'"
  fi
  value="$(git config --get "user.${which}" || true)"
  if [[ -z "${value//[[:space:]]/}" ]]; then
    die_with "$BU_EXIT_CONFIG" "remote: git config user.${which} is not set: set it in the git config of the developer"
  fi
  echo "$value" # out:return
  return 0
}

# Push refspecs to a remote with the git of the host, so the credentials and the SSH keys of the developer apply.
# The hooks of the repository are off: the release gate has run, and a hook that fails after the release commit and
# the tag exist would only strand them. The function prints nothing; git writes its own messages to stderr.
# Args:
#   $1 - remote name
#   $2... - refspecs
# Returns: the status of git
# Exits: 2 without a remote name or without a refspec
# Example: remote_push origin "HEAD:refs/heads/master" "refs/tags/v1.0.0"
remote_push() {
  local remote="${1:-}"
  if [[ -z "$remote" || "$#" -lt 2 ]]; then
    die_with "$BU_EXIT_USAGE" "remote_push: a remote name and at least one refspec are required"
  fi
  shift
  git -c core.hooksPath=/dev/null push "$remote" "$@"
}

# Fetch refspecs from a remote with the git of the host, so the credentials and the SSH keys of the developer apply.
# The function prints nothing; git writes its own messages to stderr. Only the refs named by the refspecs change.
# Args:
#   $1 - remote name
#   $2... - refspecs, at least one (for example "+refs/heads/master:refs/remotes/origin/master")
# Returns: the status of git
# Exits: 2 without a remote name or without a refspec
# Example: remote_fetch origin "+refs/heads/master:refs/remotes/origin/master"
remote_fetch() {
  local remote="${1:-}"
  if [[ -z "$remote" || "$#" -lt 2 ]]; then
    die_with "$BU_EXIT_USAGE" "remote_fetch: a remote name and at least one refspec are required"
  fi
  shift
  git fetch --quiet --no-tags "$remote" "$@"
}

return 0
