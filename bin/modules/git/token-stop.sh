#!/usr/bin/env bash
# Token Service Stop
# Stops the token-service container of docker-compose.yaml from the plugin root, whatever the working directory is.
# A service that is not running, or Docker not running, is not a failure. The container is stopped, not removed.
# Usage: bash bin/app git token-stop
# Exit codes: 0 the service is stopped or was not running, 1 compose could not stop it, 2 an argument was given
set -euo pipefail

source "${BU_ROOT}/lib/core.sh"
source "${BU_LIB}/cli.sh"

cli_set_spec \
  name        "${MODULE_NAME:-token-stop}" \
  description "${MODULE_DESCRIPTION:-Stop the token service container.}" \
  version     "${MODULE_VERSION:-1.0.0}"

main() {
  cli_parse "$@"
  if [[ "${#CLI_ARGS[@]}" -gt 0 ]]; then
    die_with "$BU_EXIT_USAGE" "token-stop: takes no argument"
  fi
  require_config "PLUGIN_ROOT" "set for the scripts a plugin supplies"

  if ! docker info >/dev/null 2>&1; then
    print_line "token-stop: Docker is not running, token-service is not running"
    return 0
  fi

  local -a compose=(docker compose -f "${PLUGIN_ROOT}/docker-compose.yaml" --project-directory "$PLUGIN_ROOT"
    --env-file "${PLUGIN_ROOT}/.env.defaults")
  if [[ -f "${PLUGIN_ROOT}/.env" ]]; then
    compose+=(--env-file "${PLUGIN_ROOT}/.env")
  fi

  local running
  if ! running="$("${compose[@]}" ps --status running --quiet token-service 2>/dev/null)"; then
    die_with "$BU_EXIT_FAILURE" "token-stop: docker compose could not read the state of token-service"
  fi
  if [[ -z "$running" ]]; then
    print_line "token-stop: token-service is not running"
    return 0
  fi

  if ! "${compose[@]}" stop token-service >/dev/null 2>&1; then
    die_with "$BU_EXIT_FAILURE" "token-stop: docker compose could not stop token-service"
  fi
  print_line "token-stop: token-service stopped"
  return 0
}

main "$@"
