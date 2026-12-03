---
paths:
  - "bin/modules/**"
---

# Shell modules

Shell command modules of the plugin: git (the daily loop start, commit, pr and check; rules-sync; release, promote, split, worktree, workflow status and setup, branch cleanup, commit lint, shims, token service) and ide (vscode profiles and project setup).

## Purpose and conventions
- Two module domains, git (17 commands) and ide (3 commands), each listed in a module.yaml; the module.yaml layout is a framework requirement (developer's answer).
- Commands run as `bash $BU_ROOT/app <domain> <command>` (bin/modules/ide/module.yaml).
- Module scripts run under `set -euo pipefail`.
- Plugin setting keys in bin/config/env.defaults start with `PLUGIN_EDOTZ_GIT_WORKFLOW_`. The branch settings are the exception: `GIT_WORKFLOW_MAIN_BRANCH` and `GIT_WORKFLOW_RELEASE_BRANCH` are defined in the project-root `.env`, which the framework loads (the process environment wins); scripts read them from the environment with `master` as the fallback in code (D49).

## Decisions
- workflow-setup is reduced to `validate`, which checks and prints the two branch settings; `--apply`, `--check` and `--init` are removed, and the rendering and preflight code is deleted (D50, T4.14).
- The branch rules are rulesets through `rules-sync` with squash merge; the classic protection command, the heredoc templates under bin/modules/git/templates and the separate command for workflow runs are retired, and workflow-status reports the recent workflow runs in its `runs` field (T6.7).
- vscode-setup prefers the vscode-server Project Manager path over the native one because the team works in WSL and remote (developer's answer).
- Commit lint behaves like CI: commitlint decides alone and there is no Merge or Revert bypass in lint-commit.sh (developer's answer; T6.15).
- The vscode-profiles.json reference in the vscode-setup.sh header is stale; the profiles directory is the only mechanism (developer's answer).

- The daily loop is `app git start <type> <name>`, `commit`, `pr` and `check`; each is registered in module.yaml and has a test under tests/git-<name>/ that builds a throwaway repository with an empty `.agentic-os` directory.
- Commands that run git or gh in the tool image do it through `tool_run`; the token of the developer is `gh auth token` (pr, branch-cleanup, the rules-sync dry run), the token of the App comes from `token_fetch` (rules-sync --apply).
- rules-sync skips a ruleset whose branch setting is unset and prints `skipped`; master always applies (D58).
- workflow-status counts the unreleased commits itself: `git_get_commit_details` and `git_conventional_commit_stats` of the framework library break on a quoted subject and drop the oldest commit. Its `runs` field comes from the gh of the host (`github_get_runs`) and is an empty array without gh, a credential, a remote or a network; the status never fails for it.

## Environment
- `bash bin/app git workflow-setup [validate]` checks the branch settings (workflow-setup.sh).
- `app git check [component]` runs the minimum check of the components of components.yaml; the same check runs in the workflow .github/workflows/status-checks.yml (job `check`).
- Commit messages are linted with `app git lint-commit <file>`; install commitlint with `npm install` in the plugin root (lint-commit.sh).

## Constraints
- A change is done when shellcheck is clean (developer's answer).
- branch-cleanup counts a branch as merged when git cherry finds no unapplied commit, also as one squashed commit on the merge base, or when a merged pull request has it as head (gh through tool_run).
- branch-cleanup never deletes the main and release branches, main, master, develop, development, staging and production (developer's answer, branch-cleanup.sh:is_protected).

## Token service start and stop
- token-start and token-stop start and stop the token-service container from the plugin root. token-start refuses with exit 3 unless the remote origin of the project is on github.com, takes the App ID and the key file from the .env of the plugin root only (absolute key path), keeps a running container, and prints one line without any App value (PLAN-plugin-02 D17, D18).
- The hook session-start/token-service calls token-start under timeout 20, discards its output and exits 0.

## Origins that are not on github.com
- `release` classifies `origin` once: a github.com origin and a repository with no origin keep the App path (token, push as the App, GitHub Release); any other origin pushes from the host with `remote_push`, with no token and no GitHub Release, and the README markers get the version line only.
- `merge` replaces the pull request on such an origin: it merges the current branch with `--no-ff`, pushes the main branch from the host and deletes the merged local branch; the subject is conventional and never `feat`, `fix`, `perf` or breaking.
- `pr` and `promote` refuse an origin that is not on github.com; `branch-cleanup` keeps its remote branches; `start`, `commit` and `check` read no remote.
