# Handoff plugin (2026-12-03, ninth close)

## State
- B-4 (PLAN-plugin-03) and B-5 are done and pushed (master 0a8011e): release on an origin that is not on github.com, `app git merge`, the `pr` host guard, `remote_fetch`, `check_minimum_all`, tests and manuals. First real release v2.1.0 is in protect.technikschutz, pushed from the host with no token.
- Nothing is uncommitted here. Local branch feat/non-github-release (merged as #25) still exists here and on origin.
- protect.technikschutz: branch fix/node-deps-security-update holds one unpublished commit 00d59a4 whose subject starts with a space (the commit before it, ee2c0ee, too). Commit lint refuses it, so check and merge are red there.

## Open
1. START: in protect.technikschutz reword 00d59a4 with `git commit --amend` (unpublished), then run `/git:merge --dry-run`. Subject: the developer chooses (the original ee2c0ee text was "fix(deps): update proxy-addr, handlebars and cross-spawn for the security advisories").
2. `app git merge` with no flag exits 2. Proposed: no flag means dry run, both flags stay an error (precedent rules-sync). Waits for the developer's go. It touches merge.sh, tests/git-merge/run.sh lines 121-122, command-reference, daily-loop, module.yaml and commands.yaml argument-hint.
3. On the developer's go: delete the reviewers' /tmp leftovers (/tmp/rv-*, /tmp/tmp.WSwY2u4LIn, /tmp/tmp.zuwbmWElxI, /tmp/merge.sh.orig, /tmp/reword-msg.txt, /tmp/changed.txt, /tmp/ls-msg.txt) and the merged branch feat/non-github-release (branch-cleanup --dry-run first).
4. /git:start in protect.technikschutz leaves commands.json and hooks.json modified (compiled artifacts); a dirty tree blocks merge.
5. Older: sdv.bewerber ^3.0 update, typo3-cms 2.x question, first nodejs-project release (D88), D7 of PLAN-plugin-02 (token-start on a fresh clone can outlast the hook's 20 seconds). Small: commands/commands.yaml:43 (check description lacks "Use when"), merge ignores --message in the pending state, bin-modules.md still says "git (17 commands)" (18 with merge).

## Decided
- The origin is the only source of the host; no github key in components.yaml.
- merge: conventional subject, type not feat, fix, perf or breaking (cliff would list the branch commits twice); pushing the branch and deleting it on origin stay the developer's.
- pr and promote refuse a non-GitHub origin; branch-cleanup keeps remote branches there.
- bin/bump-version.sh in protect.technikschutz is manual, not in Jenkins.
- Commit on master when the developer says so; ask before creating a branch.

## Traps
- The auto-mode classifier denies `reset --hard` and `commit --amend` in the sibling repo even after chat approval; allow rules in .claude/settings.local.json cover two exact `git -C` commands only.
- A Co-Authored-By trailer needs a blank line before it; git's %s joins the first paragraph and lint saw one 124-character subject.
- Tool output can arrive compressed with words dropped; re-read with awk line numbers before editing text.
- Tests need Docker (Docker Desktop WSL integration on). env -u PROJECT_ROOT in other repositories.

## Read first
Memory: MEMORY.md, project-non-github-origin-gitolite, feedback-ask-before-branch, project-token-service-hosting, feedback-orchestrator-authoring-and-review. No active plan: PLAN-plugin-03 is done.
