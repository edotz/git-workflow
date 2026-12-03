# Command reference

Every `app git` command of the plugin, and the eight git slash commands of Claude Code. Run a command in a consuming project as `bash ${BU_ROOT}/app git <command>`. `bash ${BU_ROOT}/app git <command> --help` prints its options.

The tables list the options each command reads. The common flags that `--help` prints for every command (`--verbose`, `--debug`, `--json`, `--version`) are not repeated here.

The process behind release, promote and split is in [release-and-promote.md](release-and-promote.md) and [monorepo-and-split.md](monorepo-and-split.md). The daily loop is in [daily-loop.md](daily-loop.md).

## Conventions

### Exit codes

From `bash ${BU_ROOT}/app lib exit-codes`. Each command section lists the codes it returns.

| Code | Name | Meaning |
|---|---|---|
| 0 | OK | Success. |
| 1 | FAILURE | Runtime failure, or a check that is red. |
| 2 | USAGE | Wrong arguments or an unknown mode. Also the code of a hook that blocks. |
| 3 | CONFIG | Configuration or validation failure. |
| 4 | NOT_FOUND | A required file, command, component or remote is missing. |

### Settings

Settings come from the environment. The `.env` file of the project root is loaded at start, and a variable already set in the environment wins over it. Only the names are listed here. Values belong in the project's configuration, not in this document.

| Variable | Read by | Meaning | Default |
|---|---|---|---|
| `GIT_WORKFLOW_MAIN_BRANCH` | start, pr, merge, worktree, branch-cleanup, workflow-setup, workflow-status, release, promote, split | Main branch | `master` |
| `GIT_WORKFLOW_RELEASE_BRANCH` | promote, rules-sync, workflow-setup, workflow-status, branch-cleanup | Release branch | `master` |
| `GIT_WORKFLOW_LEGACY_BRANCHES` | rules-sync, branch-cleanup | Comma separated patterns of legacy branches | unset |
| `GIT_WORKFLOW_STAGE` | rules-sync | `development` or `production` | `development` |
| `GIT_WORKFLOW_APP_ID` | rules-sync `--apply` | Numeric id of the GitHub App | required for apply |
| `GIT_WORKFLOW_WORKTREE_DIR` | worktree | Absolute base directory of worktrees | `$HOME/worktrees` |
| `TOKEN_SERVICE_URL` | release, promote, split, rules-sync | URL of the token service | `http://127.0.0.1:<port>` |
| `TOKEN_SERVICE_PORT` | release, promote, split, rules-sync, token-service | Port of the token service | `8790` |
| `TOKEN_SERVICE_HOST` | token-service | Address the token service listens on | `127.0.0.1` |
| `TOKEN_SERVICE_APP_ID` | token-service | Id of the App | required |
| `TOKEN_SERVICE_KEY_PATH` | token-service | Path of the App key file | required |
| `TOKEN_SERVICE_ORG` | token-service | Organisation the service issues tokens for | from `bin/config/token-service.json` |
| `PLUGIN_EDOTZ_GIT_WORKFLOW_STALE_DAYS` | branch-cleanup | Age in days after which an unmerged branch is stale | `30` |
| `PACKAGE_FILE` | workflow-status | File that holds the version | `package.json` |
| `CLAUDE_BIN` | commit | Optional path of the Claude CLI that drafts messages | the `claude` on `PATH` |

Credentials are not environment settings of this table. `pr`, `split` (dry run) and `branch-cleanup` use the developer's gh login (`gh auth token`). `release`, `promote`, `split` (apply) and `rules-sync` (apply) take a short-lived installation token of the App from the token service; `release` on an origin that is not on github.com takes none and pushes with the developer's own credentials. See [github-app-and-token-service.md](github-app-and-token-service.md).

## Daily loop commands

### start

Creates the branch `<type>/<name>` from the main branch, switches the checkout to it and prints the branch name. The branch has no upstream. Uncommitted changes of the working tree go along, as with `git switch`.

```text
bash ${BU_ROOT}/app git start <type> <name>
```

| Argument | Required | Meaning |
|---|---|---|
| `type` | yes | One of `feat fix docs style refactor perf test build ci chore`. |
| `name` | yes | Lower case letters and digits, with single hyphens. |

Reads `GIT_WORKFLOW_MAIN_BRANCH`. Needs Docker for the check of existing branches. Works on any origin: it reads the remote-tracking refs of `origin`, and without `origin/<main>` it prints a warning and goes on.

Exit codes: 0, 1 (branch exists locally or on origin, local main differs from `origin/<main>`, git refuses the switch), 2 (usage, unknown type, invalid name), 4 (Docker missing).

```bash
bash ${BU_ROOT}/app git start feat add-login
```

Expected output: one line, for example `feat/add-login`.

It never fetches, never reuses an existing branch and never pushes.

### commit

Commits the named paths, or exactly the staged files when no path is named, with a conventional message. Without `--message` the Claude CLI drafts the message from the staged diff of those paths, or of the whole index. The message is linted with commitlint before the commit, and the commit asks for confirmation unless `--yes` is given together with `--message`.

```text
bash ${BU_ROOT}/app git commit [--message <text>] [--yes] [<paths>...]
```

| Option | Meaning |
|---|---|
| `<paths>` | Files or directories to stage and commit. Without them the commit takes exactly the staged files and leaves unstaged and untracked files alone. |
| `-m, --message <text>` | The message. No draft is made. |
| `--yes` | Skip the confirmation. Only together with `--message`. |

Reads the git identity (`user.name`, `user.email`) and `CLAUDE_BIN`, optionally. Needs Docker. Works on any origin: it reads no remote. The confirmation reads standard input: `y` or `yes` commits, anything else cancels.

Exit codes: 0, 1 (nothing to commit in the paths, nothing staged when no path is named, not confirmed, the message is empty, git refused the commit), 2 (no provider and no `--message`), 3 (lint refused the message, git identity not set), 4 (Docker missing).

```bash
bash ${BU_ROOT}/app git commit --message 'fix(login): keep the session' --yes src/login.js
```

Expected output: the header `commit message`, the message, and a line `commit` with the short hash.

It never pushes, never commits a path it was not given or a file that is not staged, never amends, and never runs the repository hooks for its own commit. With paths, files that were staged before the command stay staged. To split a large change, stage or name one group at a time and run the command once per group; `app git changes` lists what is open.

### changes

Lists the changed files of the working tree, one per line as the state, a tab and the path. The states are `staged`, `unstaged` and `untracked`, printed in that order and sorted by path within each state. A file that is staged and changed again is listed under both, and a rename is listed as its old and its new path, so that a commit of both paths takes the whole rename. The paths are printed as they are, without git's quoting; a path with a newline stops the command with an error that names the path. A clean tree prints nothing.

```text
bash ${BU_ROOT}/app git changes
```

Takes no options. Needs Docker. Exit codes: 0, 1 (not a git repository), 4 (Docker missing).

It changes nothing. The `/git:commit` dialog reads it to propose groups of files.

### check

Runs the minimum check: the commit lint of the commits since the latest tag of each component, and the commands declared in its `checks`. Writes nothing and fetches nothing.

```text
bash ${BU_ROOT}/app git check [component]
```

| Argument | Meaning |
|---|---|
| `component` | Name of one component of `components.yaml`. Without it, every component is checked. |

Reads `components.yaml` and the commit history. Runs the declared commands on the host, from the repository root. Needs no Docker. Works on any origin: it reads no remote.

Exit codes: 0 (every component ok), 1 (one or more components red), 3 (`components.yaml` not valid), 4 (the named component is not declared).

```bash
bash ${BU_ROOT}/app git check
```

Expected output, one line per component:

```text
web: ok
api: failed
```

It never writes to the repository, never uses a token, and never pushes. Without a tag, the commit lint covers every commit of `HEAD`.

### pr

Pushes the current branch and opens the pull request as the developer. The title is the subject of the only commit of the branch, or the branch name made readable when there are several commits. The body lists the commit subjects, oldest first.

```text
bash ${BU_ROOT}/app git pr [--dry-run] [--draft]
```

| Option | Meaning |
|---|---|
| `-n, --dry-run` | Print the branch, the title and the body. Change nothing. |
| `-d, --draft` | Open the pull request as a draft. |

Reads `GIT_WORKFLOW_MAIN_BRANCH`. The apply takes the developer's token from `gh auth token` and does not read `GH_TOKEN` from the environment. The dry run needs no login and no Docker; it needs commitlint in the plugin root. The apply needs Docker and the gh login. It needs a github.com origin: an origin on another host is refused, the dry run too, before the check and the title, with a message that names `app git merge`.

Exit codes: 0, 1 (current branch is the main branch, detached `HEAD`, the minimum check is red, no commit the main branch lacks), 3 (title refused by commitlint, no developer login, origin not on github.com), 4 (no remote `origin`, git cannot list the commits, gh or Docker missing).

```bash
bash ${BU_ROOT}/app git pr --dry-run
bash ${BU_ROOT}/app git pr --draft
```

Expected output of the dry run: the header `pull request`, the branch, the title, and the body lines `- <subject>`. Expected output of the apply: a line `push` with the branch, and a line `pull request` with the URL.

It never pushes or opens a pull request while the minimum check is red, never rewrites the title, and never uses the App token. The title is checked with the length reserve described in [daily-loop.md](daily-loop.md#title).

### merge

Merges the current branch into the main branch with `--no-ff`, pushes the main branch from the developer's machine and deletes the merged local branch. It is the end of the loop on an origin that is not on github.com, where no pull request exists. A github.com origin is refused and merges through `pr`.

```text
bash ${BU_ROOT}/app git merge (--dry-run | --apply) [--message <text>]
```

| Option | Meaning |
|---|---|
| `-n, --dry-run` | Print the branch, the subject of the merge commit and the commits that join the main branch. Change nothing but the remote-tracking ref of the main branch. |
| `-a, --apply` | Merge with `--no-ff`, push the main branch with your credentials and delete the merged local branch. |
| `-m, --message <text>` | Subject of the merge commit. Default `chore: merge <branch>`. |

Reads `GIT_WORKFLOW_MAIN_BRANCH`. Needs Docker, the git identity (`user.name`, `user.email`) and your own credentials for `origin`. The command fetches the main branch of `origin` first, with the git of your machine, and refuses a local main branch that differs from it. It runs the minimum check of every component and lints the subject with `lint-commit`. The merge commit is made without the hooks of the repository, and so is the push.

The subject carries the commits of the branch only once: the commits already count for the version and the changelog, so a subject with the type `feat`, `fix` or `perf`, or a breaking change, is refused. Any other type, such as `chore`, `docs` or `refactor`, is accepted.

Exit codes: 0, 1 (current branch is the main branch, detached `HEAD`, dirty working tree, local main branch differs from `origin`, the minimum check is red, no commit the main branch lacks, conflicts, a push `origin` rejected), 2 (neither or both of `--dry-run` and `--apply`, a subject that releases or breaks), 3 (subject refused by commitlint, github.com origin, git identity not set), 4 (no remote `origin`, Docker missing).

```bash
bash ${BU_ROOT}/app git merge --dry-run
bash ${BU_ROOT}/app git merge --apply --message 'chore(web): merge feat/add-login'
```

Expected output of the dry run: the header `merge <branch>`, the lines `into`, `remote`, `message` and `commits`, and the commit subjects as `- <subject>`. Expected output of the apply: the lines `merge`, `push` and `branch`.

A conflict aborts the merge and leaves the main branch, the branch, the working tree and `origin` as they were. A push that `origin` rejects keeps the merge commit on the main branch and returns the checkout to the branch; the next apply finds the branch merged, pushes the main branch and makes no second merge commit, and the dry run names that state as `pending`.

It never pushes the branch, never deletes a branch on `origin`, never forces a push and never uses a token.

### workflow-status

Reports the state of the branch and of the components as JSON.

```text
bash ${BU_ROOT}/app git workflow-status
```

Reads `GIT_WORKFLOW_MAIN_BRANCH`, `GIT_WORKFLOW_RELEASE_BRANCH` and `PACKAGE_FILE`. Needs Docker, because git runs in the tool image. The `runs` key needs a gh login and a network; without them it is an empty array and the command still succeeds.

Exit codes: 0, 1 (a git query failed).

Output keys: `current_branch`, `current_version`, `sync_status` (`ahead_of_release`, `behind_release`), `working_tree`, `unreleased_commits` (`feat`, `fix`, `breaking`, `details` up to 50 commits), `components` (`name`, `latest_release`, `commits_since_release`, `release_branch` as `on`, `behind` or `absent`), `runs`.

It never writes and never pushes.

### branch-cleanup

Groups the local and remote branches as `merged`, `stale` or `active`, and deletes the merged ones after the confirmation. A squash-merged branch counts as merged. Protected names (the main and release branches, the patterns of `GIT_WORKFLOW_LEGACY_BRANCHES`, `main`, `master`, `develop`, `development`, `staging`, `production`) are skipped.

```text
bash ${BU_ROOT}/app git branch-cleanup [--dry-run] [--force] [--local-only | --remote-only]
```

| Option | Meaning |
|---|---|
| `-d, --dry-run` | Print the report and delete nothing. |
| `-f, --force` | Skip the confirmation and delete the merged branches. |
| `-l, --local-only` | Analyse local branches only. |
| `-r, --remote-only` | Analyse remote branches only. |

Reads `GIT_WORKFLOW_MAIN_BRANCH`, `GIT_WORKFLOW_RELEASE_BRANCH`, `GIT_WORKFLOW_LEGACY_BRANCHES`, `PLUGIN_EDOTZ_GIT_WORKFLOW_STALE_DAYS`, and the gh login (for the merged pull request lookup and for the deletion of remote branches). Runs `git fetch --prune origin` first. Needs Docker for the lookup and the remote deletion. It needs a github.com origin for the remote branches: on another origin it prints `kept the remote branches` and deletes local branches only.

Exit codes: 0, 1 (not a git repository).

```bash
bash ${BU_ROOT}/app git branch-cleanup --dry-run
```

Expected output: lines `merged: feat/add-login`, `stale: old/thing`, `active: ...`, with the `origin/` prefix for remote branches, then the line `Use --dry-run to preview, --force to skip confirmation`. Without a terminal and without `--force` it prints `Not interactive - use --force to skip the confirmation`, deletes nothing and exits 0.

A branch is deleted only when git proves that every commit of it is applied to the main branch; with `-D` for a local branch and a push of the deletion for a remote one. A branch that only a merged pull request names is kept with the line `kept <branch>`, and so are the checked-out branch, the protected names and a branch at the same commit as the main branch. Remote branches are deleted only when `origin` is on github.com and a login exists; the command fetches `origin` first and pushes each deletion with `--force-with-lease` on the tip it proved merged, so a branch that received a commit meanwhile is kept. Otherwise the remote branches are kept and the line `kept the remote branches` says why. After the confirmation or with `--force` each branch gets one line: `deleted <branch>`, `kept <branch>` or `failed <branch>`.

### worktree

Lists worktrees, prunes stale references, or creates a worktree for a new branch.

```text
bash ${BU_ROOT}/app git worktree [--list | --prune | --start <branch>]
```

| Option | Meaning |
|---|---|
| `-l, --list` | List the active worktrees. The default. |
| `-p, --prune` | Run `git worktree prune`. |
| `-s, --start <branch>` | Create the branch and its worktree from the main branch, and print the path. |

Reads `GIT_WORKFLOW_WORKTREE_DIR` and `GIT_WORKFLOW_MAIN_BRANCH`. Needs no Docker for the listing.

Exit codes: 0, 1 (worktree creation failed, the worktree exists), 3 (`GIT_WORKFLOW_WORKTREE_DIR` not absolute).

```bash
bash ${BU_ROOT}/app git worktree --list
```

Expected output: the line `Active worktrees:`, then one line per worktree as `<branch> → <path>`.

It never removes a worktree directory or a branch. Unlike `start`, `--start` does not refuse a branch that already exists: it checks that branch out in the new worktree. Use `start` to create work branches.

### lint-commit

Validates a commit message file against `commitlint.config.mjs`. The hooks call it, and so do `commit` and `pr`.

```text
bash ${BU_ROOT}/app git lint-commit <commit-msg-file>
bash ${BU_ROOT}/app git lint-commit --rules
```

| Argument | Meaning |
|---|---|
| `commit-msg-file` | File that holds the message. Required unless `--rules` is given. |
| `--rules` | Print the allowed types and the header limit of the config and exit 0. `/git:commit` reads it before it writes a message. |
| `-h, --help` | Print the usage and exit 0. |

Needs commitlint in the plugin root (`npm install`). Needs no Docker.

Exit codes: 0 (accepted), 1 (file not found, commitlint not installed, or commitlint refused the message, with commitlint's own reasons), 2 (no file argument).

```bash
printf 'added stuff\n' > msg.txt
bash ${BU_ROOT}/app git lint-commit msg.txt
```

Expected output: commitlint's report, which includes `type may not be empty`, and a non-zero exit.

It never edits the file.

### shims

Installs the git hook shims of the plugin into the hooks directory that git uses, and reports what is missing or stale.

```text
bash ${BU_ROOT}/app git shims [--check]
```

| Option | Meaning |
|---|---|
| `-c, --check` | Report only. Exit 1 when a shim is missing or stale. |

Reads no setting. The hooks directory is `core.hooksPath` when set, else the common git directory, so a worktree shares the shims of its clone. A hook file that is not an agentic-os shim is never overwritten.

Exit codes: 0 (every shim is in place), 1 (`--check` found a shim missing or stale, or a write failed), 3 (a conflict with a foreign hook file, a mapped hook without a shim file, or no mapped hook), 4 (not inside a repository, or the hook mapping is missing).

```bash
bash ${BU_ROOT}/app git shims
```

Expected output, one line per hook: `commit-msg: installed in <hooks directory>` on the first run, and `commit-msg: current` on the next.

It never overwrites a hook it does not own. See [daily-loop.md](daily-loop.md#hooks-that-guard-the-loop).

## Release commands

These commands are described at reference level. The process is in [release-and-promote.md](release-and-promote.md) and [monorepo-and-split.md](monorepo-and-split.md).

### release

Releases every component whose commits since its latest stable tag make a release. Dry run prints the plan; apply makes the release commit `chore(<component>): release <tag>`, the tag, the push, and, in a repository of one component on a github.com origin, the GitHub Release. A repository of several components makes no GitHub Release: its tags are enough. An origin that is not on github.com takes the host path: no token, no GitHub Release, and the push runs on the developer's machine with the developer's credentials. See [release-and-promote.md](release-and-promote.md#release-on-an-origin-that-is-not-on-githubcom).

```text
bash ${BU_ROOT}/app git release (--dry-run | --apply) [--draft] [--pre <channel>]
```

| Option | Meaning |
|---|---|
| `-n, --dry-run` | Per component: the next version, the tag, the files and the notes. Change nothing. |
| `-a, --apply` | Make the release commit, the tag, push them, and, in a repository of one component on a github.com origin, create the GitHub Release. |
| `-d, --draft` | Leave the GitHub Release unpublished. No effect in a repository of several components or on an origin that is not on github.com. |
| `-p, --pre <channel>` | Make a pre-release of this channel, lower case letters, for example `rc`. |

Reads `GIT_WORKFLOW_MAIN_BRANCH`, `TOKEN_SERVICE_URL`, `TOKEN_SERVICE_PORT`. Needs Docker. Apply on a github.com origin needs the token service running; apply on any origin needs the git identity set. The apply on an origin that is not on github.com needs no token service.

Exit codes: 0, 1 (runtime failure, a push the remote rejected), 2 (neither or both of `--dry-run` and `--apply`), 3 (git identity not set for apply), 4 (no remote `origin`).

```bash
bash ${BU_ROOT}/app git release --dry-run
bash ${BU_ROOT}/app git release --apply --pre rc
```

Expected output of the dry run: a header `release <component>` per component with the lines `version`, `tag` and `files`, then the notes. On an origin that is not on github.com a header `release origin` with the line `remote` comes first. Apply does the steps listed above and leaves master unchanged apart from the release commit.

It never releases a component that has no release-making commit since its tag, and the dry run never tags or pushes.

### promote

Moves the release branch to the commit of a release tag. It needs a github.com origin and refuses another one. It never moves the branch to the head of `master`. A fast-forward needs no confirmation. When the release branch is not an ancestor of the tag commit, the command is in baseline mode and needs `--confirm`.

```text
bash ${BU_ROOT}/app git promote <tag> (--dry-run | --apply) [--confirm <owner/repo>]
```

| Argument or option | Meaning |
|---|---|
| `tag` | Release tag. Required. Its commit must be the release commit `chore(<component>): release <tag>`. |
| `-n, --dry-run` | Print the commit the release branch would move to. Change nothing. |
| `-a, --apply` | Push the commit of the tag to the release branch, as the App. |
| `-c, --confirm <owner/repo>` | Needed to replace a release branch that is not an ancestor of the tag. The old head is tagged `legacy/pre-promote`. |

Reads `GIT_WORKFLOW_MAIN_BRANCH`, `GIT_WORKFLOW_RELEASE_BRANCH`, `TOKEN_SERVICE_URL`, `TOKEN_SERVICE_PORT`.

Exit codes: 0, 1 (runtime failure), 2 (no tag, neither or both flags, a diverged branch without `--confirm`, `--confirm` names another repository), 4 (the tag does not exist).

```bash
bash ${BU_ROOT}/app git promote v1.2.0 --dry-run
bash ${BU_ROOT}/app git promote v1.2.0 --apply
```

The dry run names the commit and, when the branch diverged, the divergence. Apply pushes the fast-forward. The process is in [release-and-promote.md](release-and-promote.md).

It never moves the release branch to the head of `master`, and never replaces a diverged branch without `--confirm`.

### split

Shows, or pushes, the split of one component into its child repository. Dry run prints the split head, its ancestry to the child head, and the tree difference. Apply pushes the split head to the child's main branch, and the component tags as `vX.Y.Z`. One child per apply.

```text
bash ${BU_ROOT}/app git split [<component>] --dry-run
bash ${BU_ROOT}/app git split <component> --apply [--confirm <owner/repo>]
```

| Argument or option | Meaning |
|---|---|
| `component` | The component. The dry run takes every split component without it. The apply needs exactly one. |
| `-n, --dry-run` | Print the split head, the ancestry and the tree difference. Change nothing. |
| `-a, --apply` | Push the split head and the component tags to the child, with the installation token of the App. |
| `-c, --confirm <owner/repo>` | Needed to replace a child that does not descend from the split. Its old head is kept as `legacy/pre-split`. |

Reads `GIT_WORKFLOW_MAIN_BRANCH`, `TOKEN_SERVICE_URL`, `TOKEN_SERVICE_PORT`. The dry run reads the child with the developer's gh login.

Exit codes: 0, 1 (runtime failure), 2 (the component has `split: no`, `--confirm` names another child, a child that does not descend without `--confirm`, neither or both flags, apply without exactly one component), 3 (the child's default branch differs from `GIT_WORKFLOW_MAIN_BRANCH`), 4 (component not declared).

```bash
bash ${BU_ROOT}/app git split web --dry-run
bash ${BU_ROOT}/app git split web --apply
```

It never moves a child tag that exists at another commit, which is skipped with a warning, and never replaces a child without `--confirm`.

### stage

Reports the stage of the live `master` ruleset, or switches it. The live ruleset is the source of truth: no setting stores the stage. The ruleset is compared with its development and production form from `bin/config/rulesets.yaml`, ignoring the bypass actors and the default parameters GitHub adds to a rule (for example `dismissal_restriction` and `required_reviewers`).

```text
bash ${BU_ROOT}/app git stage [<stage>] [--apply]
```

| Argument | Meaning |
|---|---|
| `<stage>` | `development` or `production`. Without it the command only reports. |
| `-a, --apply` | Switch the master ruleset with `rules-sync --apply --stage <stage>`, then read it again. Needs the stage, `GIT_WORKFLOW_APP_ID` and the token service. |

Output: `live stage: <development|production|drift|none>`, where `drift` means the live ruleset equals neither form and `none` that the repository has no master ruleset. With a stage it adds `unchanged: already <stage>`, `would switch: <live> -> <stage>` (no `--apply`) or `switched: <live> -> <stage>`. Before that it prints a warning for each other ruleset (`release`, `legacy`) that is missing or differs from `bin/config/rulesets.yaml`; the switch leaves them as they are, and `rules-sync --apply` aligns them.

Reads `GIT_WORKFLOW_APP_ID`, `GIT_WORKFLOW_RELEASE_BRANCH`, `GIT_WORKFLOW_LEGACY_BRANCHES`, `TOKEN_SERVICE_URL`, `TOKEN_SERVICE_PORT`; the report uses the gh login of the developer. Needs Docker, gh and `curl`.

Exit codes: 0, 1 (a ruleset cannot be read, the live ruleset is not in the stage after the switch), 2 (unknown stage, `--apply` without a stage), 3 (`GIT_WORKFLOW_APP_ID` missing or not numeric on apply).

```bash
bash ${BU_ROOT}/app git stage production --apply
```

The switch runs `rules-sync`, which writes every managed ruleset: `release` and `legacy` are the same in both stages and change only when they differ from the file. It never changes a ruleset when the live stage already is the stage asked for.

### rules-sync

Creates or updates the branch rulesets of the repository from `bin/config/rulesets.yaml`, as the App.

```text
bash ${BU_ROOT}/app git rules-sync [--dry-run | --apply] [--stage <development|production>]
```

| Option | Meaning |
|---|---|
| `-n, --dry-run` | Default. Per ruleset: create, update, unchanged or skipped. Change nothing. |
| `-a, --apply` | Create or update the rulesets. Needs `GIT_WORKFLOW_APP_ID`. |
| `-s, --stage <stage>` | `development` or `production`. Default `GIT_WORKFLOW_STAGE`, else `development`. `app git stage` reports and switches the stage of the live ruleset. |

Reads `GIT_WORKFLOW_STAGE`, `GIT_WORKFLOW_APP_ID`, `GIT_WORKFLOW_RELEASE_BRANCH`, `GIT_WORKFLOW_LEGACY_BRANCHES`, `TOKEN_SERVICE_URL`, `TOKEN_SERVICE_PORT`. Needs Docker and `curl`.

Exit codes: 0, 1 (runtime failure), 2 (both `--dry-run` and `--apply`, an unknown ruleset or stage), 3 (`GIT_WORKFLOW_APP_ID` missing or not numeric on apply, `rulesets.yaml` not valid).

```bash
bash ${BU_ROOT}/app git rules-sync --dry-run --stage production
```

Expected output: one line per ruleset with its action.

A live ruleset counts as unchanged when it holds everything the file names; parameters GitHub adds by default do not make an update. It never touches or deletes a ruleset that the file does not name. A ruleset or a classic branch protection that still covers a managed branch is named in the output and left alone. See [rulesets-and-ci.md](rulesets-and-ci.md).

## Setup commands

### workflow-setup

Validates `GIT_WORKFLOW_MAIN_BRANCH` and `GIT_WORKFLOW_RELEASE_BRANCH` and prints them. The `apply`, `check` and `init` forms are removed; rulesets are applied with `rules-sync`.

```text
bash ${BU_ROOT}/app git workflow-setup [validate]
```

Reads `GIT_WORKFLOW_MAIN_BRANCH` and `GIT_WORKFLOW_RELEASE_BRANCH`, both defaulting to `master`.

Exit codes: 0, 2 (unknown option or command, or a removed form), 3 (a branch setting holds whitespace).

```bash
bash ${BU_ROOT}/app git workflow-setup
```

Expected output:

```text
GIT_WORKFLOW_MAIN_BRANCH    : master
GIT_WORKFLOW_RELEASE_BRANCH : master
```

It never writes a setting.

### token-service

Runs the token service: a local server that issues one-hour installation tokens of the GitHub App, narrowed to one repository and one permission set, to the members of the organisation. It runs as a long-lived process. It takes its settings from the environment only; `--help` is not supported.

```text
TOKEN_SERVICE_APP_ID=<app-id> TOKEN_SERVICE_KEY_PATH=<path-to-key> bash ${BU_ROOT}/app git token-service
```

| Variable | Meaning |
|---|---|
| `TOKEN_SERVICE_APP_ID` | Id of the App. Required. |
| `TOKEN_SERVICE_KEY_PATH` | Path of the App's private key file. Required. The key is read from this path and is never copied into an image. |
| `TOKEN_SERVICE_HOST` | Address to listen on. Default `127.0.0.1`, so only the machine itself reaches the service. The container sets `0.0.0.0` and publishes its port on `127.0.0.1` only. |
| `TOKEN_SERVICE_PORT` | Port to listen on. Default `8790`. |
| `TOKEN_SERVICE_ORG` | Organisation. Default from `bin/config/token-service.json`. |

Exit codes: 1 (a required variable is missing, or the service stops with an error).

Without the required variables it prints `TOKEN_SERVICE_APP_ID and TOKEN_SERVICE_KEY_PATH are required` and exits 1.

It never prints or stores the key. The permission sets are in `bin/config/token-service.json`; see [github-app-and-token-service.md](github-app-and-token-service.md).

### token-start

Starts the `token-service` container of the plugin's `docker-compose.yaml`, so that `release`, `promote`, `split` and `rules-sync` find a service at the default address. The `session-start/token-service` hook calls it when a session opens, under `timeout 20`, discards its output and exits 0; run it by hand when the hook did not start the service or was cut off by its bound.

```text
bash ${BU_ROOT}/app git token-start
```

It takes no argument. It starts the service only for a project whose remote `origin` is on github.com (a github.com remote origin); any other project, and a directory that is no repository, is refused with exit 3. The App ID and the key file come from `TOKEN_SERVICE_APP_ID` and `TOKEN_SERVICE_KEY_FILE` in the `.env` of the plugin root and nowhere else: a value of the shell is removed from the environment of compose. The key file must be an absolute path to an existing file.

Compose runs with the plugin root as project directory, whatever the working directory is. A running container is kept as it is. A missing image is built, and a first build can take longer than the 20 seconds of the hook: run the command once by hand then. It never passes `--build`, so a change of a pin is built by hand (see [github-app-and-token-service.md](github-app-and-token-service.md)).

Exit codes: 0 (started or already running), 1 (Docker is not running, or compose could not start or read the service), 2 (an argument was given), 3 (the project has no github.com remote origin, `TOKEN_SERVICE_APP_ID` or `TOKEN_SERVICE_KEY_FILE` is empty, the key path is not absolute or not a file), 4 (the `.env` of the plugin root is missing).

```bash
bash ${BU_ROOT}/app git token-start
```

Expected output: one line, `token-start: token-service started` or `token-start: token-service is already running`. A refusal prints one line with the reason. It never prints the App ID, the key path or the output of compose.

### token-stop

Stops the `token-service` container. Nothing stops it at the end of a session, because a second open session may still need it; stop it by hand when the work is done.

```text
bash ${BU_ROOT}/app git token-stop
```

It takes no argument and works from any directory. The container is stopped, not removed. A service that is not running, or Docker not running, is not a failure.

Exit codes: 0 (stopped, or was not running), 1 (compose could not read the state or stop the service), 2 (an argument was given).

```bash
bash ${BU_ROOT}/app git token-stop
```

Expected output: one line, `token-stop: token-service stopped` or `token-stop: token-service is not running`.

## Slash commands

The nine git slash commands are defined in `commands/commands.yaml` and dispatch with one blueprint each: with arguments, each runs `bash ${BU_ROOT}/app git <name> $ARGUMENTS`, reports the output unchanged, and adds nothing. Three of them open a dialog with the developer when they are typed without arguments (see the table below). Their options, environment variables and exit codes are those of the `app git` command they run, listed above. The arguments are passed as typed after the slash command.

| Slash command | Runs | Argument hint |
|---|---|---|
| `/git:start` | `app git start` | `[<type> <name>]` |
| `/git:commit` | `app git commit` | `[<paths>] [--message <text>] [--yes]` |
| `/git:check` | `app git check` | `[component]` |
| `/git:pr` | `app git pr` | `[--dry-run] [--draft]` |
| `/git:release` | `app git release` | `[--dry-run\|--apply] [--draft] [--pre <channel>]` |
| `/git:promote` | `app git promote` | `<tag> [--dry-run\|--apply]` |
| `/git:stage` | `app git stage` | `[<development\|production>] [--apply]` |
| `/git:rules-sync` | `app git rules-sync` | `[--dry-run\|--apply] [--stage <development\|production>]` |
| `/git:split` | `app git split` | `[component] --dry-run` or `<component> --apply [--confirm <owner/repo>]` |

Commands run on the branch that is checked out in the project root (`PROJECT_ROOT`), whichever directory of the project they are started in. `commit` reads a relative path from the directory it was started in.

Typed without all of their arguments, three commands ask first and then run the `app git` command with the answers:

- `/git:start` asks for the type (feat, fix, chore, docs or another of the ten) and the name, proposed from the conversation, for whichever of the two was not typed, then runs `app git start <type> <name>`.
- `/git:commit` runs `app git changes`. With only staged files it writes one message and commits the index. With more changes it asks whether to commit the staged files, everything as one commit, or to split into groups; for a split it proposes groups of files with a message each, asks once, then runs `app git commit --message <message> --yes <paths>` per group. The message is written in the session because the shell gives the command no standard input.
- `/git:stage` with no stage reports the live stage. With a stage it shows the dry run, asks, and on a yes runs the command again with `--apply`.

The dialog of `/git:commit` runs unless both `--message` and `--yes` are typed; typed paths are then the scope. `/git:stage` asks only when `--apply` is typed without a stage, and before the switch. With everything typed, nothing is asked.

Each slash command takes the options, settings and exit codes of the `app git` command in the table above; its output is the output of that command.

| Slash command | Example | Never |
|---|---|---|
| `/git:start` | `/git:start feat add-login` | Reuses an existing branch. |
| `/git:commit` | `/git:commit`, `/git:commit src/login.js --message "feat(login): keep the session after a reload" --yes` | Pushes, or commits paths that were not named. Without `--message` and `--yes` the confirmation gets no answer, and the commit is declined with `commit: not confirmed, nothing was committed`. |
| `/git:check` | `/git:check web` | Writes to the repository. |
| `/git:pr` | `/git:pr --dry-run`, `/git:pr --draft` | Uses `gh pr create --fill`. Pushes while the minimum check is red. |
| `/git:release` | `/git:release --dry-run` | Publishes or tags in a dry run. |
| `/git:promote` | `/git:promote v1.2.0 --dry-run` | Moves the release branch to the head of `master`. |
| `/git:stage` | `/git:stage production` | Switches without the dry run and the question, or switches when the live stage already is the stage. |
| `/git:rules-sync` | `/git:rules-sync --dry-run --stage production` | Touches a ruleset that `rulesets.yaml` does not name. |
| `/git:split` | `/git:split web --dry-run` | Replaces a child without `--confirm`, or splits more than one child per apply. |
