# PLAN-plugin-03
Generated from PLAN-plugin-03.json, do not edit.

**Goal:** app git release works on an origin that is not on github.com: it skips the token service and the GitHub Release, still writes the version file, CHANGELOG.md, the release commit and the tag, and pushes commit and tag from the host with the developer's own credentials; start, commit and check are proven on such an origin.

## Abstract

### Summary

release.sh classifies the remote origin once. On a github.com origin, or with no origin, nothing changes. On any other origin, apply makes no token request, pushes the branch and the tag with the git of the host through a new function of bin/lib/remote.sh, and creates no GitHub Release. The README markers get only the version line, and the dry run says what the apply will do. Two new tests prove it: a release applied against a local bare repository that stands for a non-GitHub origin, and start, commit and check run in a repository with such an origin. The manuals describe the second path and say that promote, pr and branch-cleanup stay on github.com.

### Outcome

In a repository whose origin is, for example, git@git.edotz.de:protect-technikschutz.git, app git release --apply makes the release commit and the tag in the tool image and pushes both from the host. No token service runs or is asked, and no GitHub Release is attempted. A github.com repository releases exactly as before, and /git:start, /git:commit and /git:check work in the non-GitHub repository.

### Phases

- P1 Release and daily loop on a non-GitHub origin: 4 tasks

### Cost

3 bash-author runs (release.sh with remote.sh and module.yaml, the release and push tests, the loop test), each followed by one bash-reviewer review, plus one inline edit of eight manual and skill files and a compile.

### Decisions to confirm

none

### Open points

none

### Risks

The push runs with the host git and its credentials and without the hooks of the repository, so a missing key or a branch rule of the remote ends the apply after the local commit and tag exist; the next apply finds the tag pending and pushes again. The fixture proves the push against a local bare repository, not against git.edotz.de over SSH. promote still refuses a non-GitHub origin, and pr and branch-cleanup need gh; the loop test proves only start, commit and check. The loop commands were judged free of GitHub by reading, so the loop test may show a dependency that needs an amendment.

### Success

bash tests/git-release/non-github.sh and bash tests/git-loop/non-github.sh print ok for every case, tests/git-remote/run.sh, tests/git-release/dry-run.sh and tests/git-release/multi.sh still pass, and the first real release in protect-technikschutz pushes the release commit and the tag with no token-service message.

**Track:** deliberative  **Items:** B-4
**Status:** active  **Mode:** subagents
**Follows:** PLAN-plugin-02

## P1 Release and daily loop on a non-GitHub origin (detailed)

| Title | Task | Owner | Depends | Status |
|---|---|---|---|---|
| Give release.sh the non-GitHub path and remote.sh a host push function | T1.1 | bash-author | - | pending |
| Write the tests of the host push and of the non-GitHub apply against a bare repository | T1.2 | bash-author | T1.1 | pending |
| Write the test that runs start, commit and check in a repository with a non-GitHub origin | T1.4 | bash-author | - | pending |
| Describe the non-GitHub release and the GitHub-only commands in the manuals | T1.3 | inline | T1.1, T1.2, T1.4 | pending |

**Give release.sh the non-GitHub path and remote.sh a host push function** (T1.1)
- Why: Today _release_remote dies for any origin that is not github.com and apply needs the token service, so a repository on git.edotz.de cannot be released with the plugin.
- Result: release.sh holds a second path for an origin that is not on github.com, remote.sh holds the host push, and module.yaml says so.
- Done: The verify run exits 0, and a reader sees one classification in main, no token_fetch and no gh call on the non-GitHub path, one remote_push call per tag, and the unchanged GitHub path.
- Fails: Without it a repository on a non-GitHub host cannot release, and a careless change would break the GitHub release (token, GitHub Release) that the pilot proved.
- Carries: PLAN-plugin-03:D1; PLAN-plugin-03:D2; PLAN-plugin-03:D4; PLAN-plugin-03:D8
- Produces: remote_push remote_push <remote> <refspec>... : host git -c core.hooksPath=/dev/null push, no output of its own, returns the status of git
- Produces: remote item, non-GitHub dry run info item 'remote' with the value 'origin is not on github.com: no token, no GitHub Release, the push runs on this machine with your credentials'
- Produces: pending line, non-GitHub <tag> is HEAD: apply makes sure the tag is pushed
- Produces: skip item, non-GitHub apply info item 'GitHub Release' with the value '<tag> skipped: the remote origin is not on github.com'
- Produces: push item ok item 'push' with the value '<main branch> and <tag>'

**Write the tests of the host push and of the non-GitHub apply against a bare repository** (T1.2)
- Why: The earlier fixture could not apply because release.sh pushed to github.com only; with a bare repository as origin the apply path can now be proved without a network.
- Result: Tests that prove the host push, the non-GitHub apply, the repeat, the pending push and the unchanged GitHub and no-origin behavior.
- Done: bash tests/git-release/non-github.sh and bash tests/git-remote/run.sh print one ok line per case and exit 0.
- Fails: Without them the apply of the new path is checked only by the first real release, and a change that makes a github.com repository skip its GitHub Release would pass unseen.
- Carries: PLAN-plugin-03:D2; PLAN-plugin-03:D5; PLAN-plugin-03:D7; PLAN-plugin-03:D8; PLAN-plugin-03:D10; PLAN-plugin-03:D11
- Consumes: T1.1 remote_push remote_push <remote> <refspec>... : host git -c core.hooksPath=/dev/null push, no output of its own, returns the status of git
- Consumes: T1.1 remote item, non-GitHub dry run info item 'remote' with the value 'origin is not on github.com: no token, no GitHub Release, the push runs on this machine with your credentials'
- Consumes: T1.1 pending line, non-GitHub <tag> is HEAD: apply makes sure the tag is pushed
- Consumes: T1.1 skip item, non-GitHub apply info item 'GitHub Release' with the value '<tag> skipped: the remote origin is not on github.com'
- Consumes: T1.1 push item ok item 'push' with the value '<main branch> and <tag>'

**Write the test that runs start, commit and check in a repository with a non-GitHub origin** (T1.4)
- Why: The loop commands were judged free of GitHub by reading the code only; a developer who works on git.edotz.de needs them proven on that kind of origin.
- Result: A test that proves start, commit and check on a non-GitHub origin, fetched and unfetched.
- Done: bash tests/git-loop/non-github.sh prints one ok line per case and exits 0.
- Fails: Without it a hidden GitHub dependency of start, commit or check shows only when a developer on a non-GitHub repository hits it.
- Carries: PLAN-plugin-03:D6; PLAN-plugin-03:D7; PLAN-plugin-03:D10

**Describe the non-GitHub release and the GitHub-only commands in the manuals** (T1.3)
- Why: The manuals state that origin must be a github.com repository, which stops being true for release, start, commit and check.
- Result: A reader learns which origins take which path and which commands need github.com.
- Done: The verify run exits 0 and each manual names what it was asked to carry.
- Carries: PLAN-plugin-03:D1; PLAN-plugin-03:D2; PLAN-plugin-03:D3; PLAN-plugin-03:D6; PLAN-plugin-03:D9

Gate: bash tests/git-release/non-github.sh && bash tests/git-loop/non-github.sh && bash tests/git-remote/run.sh && bash tests/git-release/dry-run.sh && bash tests/git-release/multi.sh

## Review focus

- T1.1: A github.com origin and a repository with no origin keep every line of today's behavior, including the GitHub Release and the App token; only an origin that exists and is not on github.com takes the new path.
- T1.1: The host push neither reads nor prints a token or key; no GH_TOKEN is set on the non-GitHub path, and a failed push gives one clear line that says the commit and tag stay local and apply can be run again.
- T1.1: The host push runs with hooks off, as the release commit does; no hook of the repository can stop it after the commit and tag exist.
- T1.2: The test cannot reach a real remote, a real token service or the developer's git config: the origin is a bare repository in the temp directory and the token URL points at a closed port.
- T1.4: A case that passes may only mean the command ignored the origin; each case must name what it proves about a non-GitHub origin, and the test cannot reach a real remote or the developer's git config.
- T1.1: With several components a failed push of a later component leaves the earlier tags pushed and the rerun finds the rest pending (the defect of PLAN-plugin T3.6).

## Review reports

- order: /home/ohoeft/workspace/edotz.git-workflow/.claude/session/a24bcf21/reports/PLAN-plugin-03/plan-review-order.md
- registrations: /home/ohoeft/workspace/edotz.git-workflow/.claude/session/a24bcf21/reports/PLAN-plugin-03/plan-review-registrations.md
- assumed-code: /home/ohoeft/workspace/edotz.git-workflow/.claude/session/a24bcf21/reports/PLAN-plugin-03/plan-review-assumed-code.md
- precedent: /home/ohoeft/workspace/edotz.git-workflow/.claude/session/a24bcf21/reports/PLAN-plugin-03/plan-review-precedent.md
- proofs: /home/ohoeft/workspace/edotz.git-workflow/.claude/session/a24bcf21/reports/PLAN-plugin-03/plan-review-proofs.md

## Decisions

- D1 [decided] What does the README get between the release markers on a non-GitHub origin? -> Only 'Version <version>'; the link line is left out (No GitHub Release exists there, and the web address of a git.edotz.de tag cannot be derived from the remote URL.; owner, 2026-12-02, plan-only)
- D2 [decided] Which origins take the non-GitHub path? -> An origin that exists and is not on github.com; a github.com origin and a repository with no origin keep today's path (The existing dry-run fixtures have no origin and expect the GitHub wording, and remote_on_github returns 1 for a missing remote too.; owner, 2026-12-02, durable)
- D3 [decided] Does promote also learn the non-GitHub origin? -> No: promote stays github.com only and the manual says so (The goal of B-4 names the release command only, the first target needs only a tag, and promote on another host depends on how that host protects a branch.; owner, 2026-12-02, durable)
- D4 [decided] How does the host push run? -> A new function remote_push in bin/lib/remote.sh that runs the git of the host, called by release.sh (The framework prefers a library function to a raw call, remote.sh already holds the remote helpers, and the tool image has no SSH keys, so the push cannot run in it.; owner, 2026-12-02, plan-only)
- D5 [decided] How is the non-GitHub apply proved? -> By a fixture test against a local bare repository; the live proof is the developer's first release of protect-technikschutz (A bare repository is a non-GitHub origin that needs no network, key or token service, and a live task would push a real release to another repository.; owner, 2026-12-02, plan-only)
- D6 [decided] How far does the plan go for the daily loop on a non-GitHub origin? -> start, commit and check are proven on a non-GitHub origin by a test of their own; the manuals say that pr, promote and branch-cleanup need a github.com origin (The developer wants /git:start and the rest of the loop in non-GitHub repositories; the code shows no GitHub dependency in them, but that was judged by reading only.; owner, 2026-12-02, durable)
- D7 [decided] Is each test a task of its own? -> Yes: the release and push tests and the loop test are separate tasks written by a second author (A defect in the code is not copied into its own proof, at the cost of one more author run and review.; owner, 2026-12-02, plan-only)
- D8 [decided] Does the non-GitHub host push run the hooks of the repository? -> No: remote_push runs git with core.hooksPath /dev/null, as the release commit and the GitHub push do. (The release gate has already run the minimum check; a pre-push hook that failed afterwards would only strand the release commit and the tag (PLAN-plugin D37).; owner, 2026-12-02, plan-only)
- D9 [decided] Which files with now-false GitHub-only text does the manuals task cover? -> All of them: the three planned manuals plus troubleshooting, overview, daily-loop, the skill reference and the skill blueprint; the manuals task depends on all three other tasks and ends with compile all and lint snapshots. (Eight files state that the release needs github.com or the token service and no task wrote them; PLAN-plugin-02 had the same gap and fixed it the same way (its D14).; owner, 2026-12-02, plan-only)
- D10 [decided] How are the proofs of the tasks made able to fail? -> T1.1 verify greps remote_push in both files; the two test tasks put a stub gh and a stub curl on the host PATH and assert no call; the manuals verify greps the new and the removed phrases; the briefs name the fixture setup; the release and push test task has target change. (The verify of the code task passed with no change, nothing trapped gh or a token request, and the greps proved presence only.; owner, 2026-12-02, plan-only)
- D11 [decided] Does the release and push test cover several components and a failed push? -> Yes: a two-component case where the second push is rejected, the first tag is on the origin and a rerun pushes the rest. (A failed push stranded the earlier component's tag in PLAN-plugin T3.6; T1.1 pushes per component and the fixture had one component only.; owner, 2026-12-02, plan-only)

## Revisions

- 2026-12-02 Review round 1: hooks off for the host push (D8), all files with stale GitHub-only text join the manuals task (D9), proofs that can fail (D10) and a two-component failed-push case (D11) (affects T1.1, T1.2, T1.3, T1.4, D8, D9, D10, D11) -- The five lenses found stale GitHub-only text in files no task wrote, a code task whose verify passes with no change, no trap for gh or a token request, no failed-push case with several components, and an unproven pre-push hook on the host push (claude)
