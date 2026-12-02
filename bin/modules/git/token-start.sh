#!/usr/bin/env bash
# Token Service Start
# Starts the token-service container of docker-compose.yaml from the plugin root when the project is a GitHub
# repository, whatever the working directory is. A running container is kept as it is. The App ID and the key file
# come from the .env of the plugin root; neither is printed, and the output of compose is not shown because a
# failure of the key mount names the key path.
# Usage: bash bin/app git token-start
# Exit codes: 0 the service is running, 1 Docker is not running or compose could not start the service,
#             2 an argument was given, 3 the project has no github.com remote origin, a setting is empty in the
#             .env of the plugin root or the key file is missing, 4 the .env of the plugin root is missing
set -euo pipefail

source "${BU_ROOT}/lib/core.sh"
source "${BU_LIB}/cli.sh"
source "${PLUGIN_LIB}/remote.sh"

cli_set_spec \
  name        "${MODULE_NAME:-token-start}" \
  description "${MODULE_DESCRIPTION:-Start the token service container when the project is a GitHub repository.}" \
  version     "${MODULE_VERSION:-1.0.0}"

main() {
  cli_parse "$@"
  if [[ "${#CLI_ARGS[@]}" -gt 0 ]]; then
    die_with "$BU_EXIT_USAGE" "token-start: takes no argument"
  fi
  require_config "PLUGIN_ROOT" "set for the scripts a plugin supplies"

  cd "$PROJECT_ROOT"
  if ! remote_on_github; then
    die_with "$BU_EXIT_CONFIG" "token-start: the project has no github.com remote origin, the token service is for GitHub repositories"
  fi

  local env_file="${PLUGIN_ROOT}/.env" app_id key_file
  require_file "$env_file" "plugin .env"
  app_id="$(env_get_value "$env_file" TOKEN_SERVICE_APP_ID)"
  key_file="$(env_get_value "$env_file" TOKEN_SERVICE_KEY_FILE)"
  if [[ -z "$app_id" || -z "$key_file" ]]; then
    die_with "$BU_EXIT_CONFIG" "token-start: TOKEN_SERVICE_APP_ID and TOKEN_SERVICE_KEY_FILE must be set in the .env of the plugin root"
  fi
  # Compose reads a source that does not start with a slash as a named volume, and a missing bind source is created as
  # a directory owned by root.
  if [[ "$key_file" != /* ]]; then
    die_with "$BU_EXIT_CONFIG" "token-start: TOKEN_SERVICE_KEY_FILE of the .env of the plugin root must be an absolute path"
  fi
  if [[ ! -f "$key_file" ]]; then
    die_with "$BU_EXIT_CONFIG" "token-start: TOKEN_SERVICE_KEY_FILE of the .env of the plugin root is not a file"
  fi

  if ! docker info >/dev/null 2>&1; then
    die_with "$BU_EXIT_FAILURE" "token-start: Docker is not running"
  fi

  # Compose lets a shell variable win over --env-file: the App comes from the .env of the plugin root only (D5), so the
  # two settings that were checked above are removed from the environment of compose.
  local -a compose=(env -u TOKEN_SERVICE_APP_ID -u TOKEN_SERVICE_KEY_FILE
    docker compose -f "${PLUGIN_ROOT}/docker-compose.yaml" --project-directory "$PLUGIN_ROOT"
    --env-file "${PLUGIN_ROOT}/.env.defaults" --env-file "$env_file")
  export TOKEN_SERVICE_UID="${TOKEN_SERVICE_UID:-$UID}"
  export TOKEN_SERVICE_GID="${TOKEN_SERVICE_GID:-${GROUPS[0]}}"

  local running
  if ! running="$("${compose[@]}" ps --status running --quiet token-service 2>/dev/null)"; then
    die_with "$BU_EXIT_FAILURE" "token-start: docker compose could not read the state of token-service; run the start command of docs/github-app-and-token-service.md by hand to see why"
  fi
  if [[ -n "$running" ]]; then
    print_line "token-start: token-service is already running"
    return 0
  fi

  if ! "${compose[@]}" up -d token-service >/dev/null 2>&1; then
    die_with "$BU_EXIT_FAILURE" "token-start: docker compose could not start token-service; run the start command of docs/github-app-and-token-service.md by hand to see why"
  fi
  print_line "token-start: token-service started"
  return 0
}

main "$@"
