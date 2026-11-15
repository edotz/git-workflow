# Handoff plugin (2026-11-15, seventh close)

## State
- /git:commit now reads `app git lint-commit --rules` first, writes one line of at most 72 characters without a body and retries a lint refusal at most twice (a360bdb, compiled, model stays haiku). The planner has the git-workflow skill (86cf5a1).
- B-3 "Start the token service at session start" is planned: PLAN-plugin-02 is written and was reviewed with five lenses in two rounds (D1 to D16, T1.5 live check added). All five tasks are pending. Commits a360bdb, 08350af and 86cf5a1 are pushed to master; a direct push works there now.
- Nothing is uncommitted in this repository. The token service is stopped. The db/v3.0.1 split to the php-project child is done.

## Open
1. START: author PLAN-plugin-02: /aos:bash-authoring for T1.1 (token-start, token-stop, module.yaml) and T1.3 (test), /aos:hook-authoring for T1.2 (hook), T1.4 and T1.5 inline. T1.5 needs the plugin .env to hold the App ID and key file; no reviewer read it.
2. Check that the write scopes bin/modules, bin/hooks and . match declared scopes: plan write accepted them, the review found no scope registry.
3. The gate of PLAN-plugin-02 runs lint hooks, which passes with the hook disabled; the verify of T1.4 covers the enable.
4. sdv.bewerber: constraints ^3.0, vcs entries, composer update; bin/composer-dev line 32 writes ^2.0; D9 of PLAN-migration-02 names 2.x.
5. Questions for the developer: what typo3-cms 2.x holds; whether cli and nodejs-project follow 3.x. Then the first nodejs-project release as a continuation plan (D88).

## Decided
- Git commands stay on haiku; the blueprints change, not the model.
- The logic is in the module commands token-start and token-stop; the hook only calls token-start under timeout 20 and exits 0 (D5, D6, D11): a command run by hand needs the reason, a session start must not fail or print.
- No stop at session end: it would cut off a second open session (D3). The manual stop is token-stop.
- Every project with the plugin starts the service; the App comes from the plugin .env and a running container is kept (D1, D4).

## Traps
- app git token-service already is the Node service itself: new commands need other names.
- The agent was denied reads of the php-project checkout and of the plugin .env: ask the developer to run commands there.
- The live ruleset decides direct pushes, not GIT_WORKFLOW_STAGE: php-project refused one until the developer changed the rules.
- A hook enabled without a compile leaves the hook inventory snapshot stale and lint snapshots fails.
- grep -q over two files passes on one match: grep each file.
- plan amend --dry-run writes: test the jq program on a copy.
- Still true: env -u PROJECT_ROOT in other repositories; push and pull by https with the gh credential.

## Read first
Memory: MEMORY.md, feedback-git-commands-stay-on-haiku, project-token-service-hosting, reference-production-app, project-git-workflow-live-ruleset-stage-drift, feedback-plan-amend-dry-run, project-sdv-bewerber-driver. Plan: PLAN-plugin-02 and its review reports in .claude/session/a24bcf21/reports/PLAN-plugin-02.
