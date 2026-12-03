# Handoff plugin (2026-12-02, eighth close)

## State
- B-3 is done: token-start and token-stop (module commands, GitHub-origin projects only), the hook session-start/token-service, tests/token-service/start-stop.sh and the docs are committed and pushed (fead75b, 75cccd4, 6ede1b6). PLAN-plugin-02 is done; the live proof passed (stop, start, 401). The container runs with the production App from the plugin .env.
- B-4 "Release on non-GitHub remotes" is planned: PLAN-plugin-03 (pushed, cf8444e) was reviewed with five lenses in one round; D1 to D11 are decided. All four tasks are pending.
- protect.technikschutz: components.yaml (one component, package.json) is written there but uncommitted; the baseline tag v2.0.11 on 50cd258 is pushed and the old 0.3.x tags are deleted.
- Nothing is uncommitted in this repository; everything is pushed.

## Open
1. START: author PLAN-plugin-03: T1.1 (release.sh, remote_push in remote.sh, module.yaml) and T1.4 (tests/git-loop/non-github.sh) together through /aos:bash-authoring, then T1.2 (release and push tests), then T1.3 inline (eight docs and skill files, ends with compile all and lint snapshots). Review each bash task with bash-reviewer.
2. After PLAN-plugin-03: commit components.yaml in protect.technikschutz, make its first release (dry run, apply on the developer's go); decide whether Jenkins keeps bumping the version or bin/bump-version.sh retires.
3. No decision yet: D7 of PLAN-plugin-02 (no --build) with the hook's 20 seconds can cut a first image build; run token-start once by hand on a fresh clone.
4. Older items stay as in the previous handoff: sdv.bewerber ^3.0 update, the typo3-cms 2.x question, the first nodejs-project release (D88).

## Decided
- token-start starts the service only for a project whose origin is on github.com; the App comes from the plugin .env only, the key path must be absolute, a failing compose ps is a refusal (D17, D18 of PLAN-plugin-02).
- Release on a non-GitHub origin: only an existing non-github.com origin takes the path; the push is remote_push with hooks off; the README gets the version line only; promote, pr and branch-cleanup stay github.com only; start, commit and check are proven by a test; the fixture is the proof and the first real release is the live proof (PLAN-plugin-03 D1 to D11).

## Traps
- /aos:hook-authoring takes hook tasks only: bash-author and inline tasks need their own route.
- The agent cannot read the plugin .env: ask the developer for a command that prints no values. app git token-start on the running container is a safe check of the settings; it keeps the container.
- The key path in the plugin .env must not start with ~: compose reads it as a volume name.
- plan amend --dry-run writes: test the jq program on a copy.
- GIT_WORKFLOW_RELEASE_BRANCH=1.x is exported in the shell and wins over any .env.
- A review report is stored unchanged from the agent transcript: source core.sh and adapters/claude/agent.sh in a bash -c and call adapter_agent_text.
- bash-reviewer ran rm -rf /tmp/tmp.* once; it counted nothing removed.
- Still true: env -u PROJECT_ROOT in other repositories.

## Read first
Memory: MEMORY.md, project-token-service-hosting, reference-production-app, feedback-plan-amend-dry-run, feedback-orchestrator-authoring-and-review, project-sdv-bewerber-driver. Plan: PLAN-plugin-03 and its review reports in .claude/session/a24bcf21/reports/PLAN-plugin-03.
