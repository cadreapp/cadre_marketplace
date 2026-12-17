---
name: break-check
description: Break check: breaks each branch a change adds or changes and records the proof. Use when a task's tests are green, before a PR, or to write a repository's .break-check.json.
---

# Break check

A test is real only if it fails when its code breaks. A break check shows it: break one **branch** on purpose, see a named test fail, undo the break. EP-G4 asks it of every branch a change adds or changes, and says what a branch is. This plugin ships the **runner** that does the breaking and keeps the record, reading each repository's settings from its `.break-check.json`, so the check costs few tokens and each branch is proven once.

- **Break:** the smallest change to one branch that still compiles (see [Breaks](#breaks)). Its **swap** is the pair `from` → `to`: the exact text it replaces, and the text it puts there.
- **Proof:** a line in the **ledger**, written by the runner alone, when a test it names failed on a break, on tests that ran green just before. A proof starts from green tests: the red step of TDD fails because the code is not there yet, not because of the branch.
- **Fresh:** a proof whose file is unchanged since it ran, whose test files are unchanged or have only gained lines (every line they had still there, in order: a test added beside the one that caught the break), and whose `from` still occurs exactly once.
- **Stale:** a proof whose file changed since, or one of whose test files lost or changed a line; the runner replays it.
- **Gone:** a proof whose `from` no longer occurs exactly once, or whose test file is missing; its branch needs a new break.

## Before you start

1. `ruby --version` prints Ruby 3.2 or later. An older one (macOS's `/usr/bin/ruby` is 2.6) makes the runner exit 2: put a newer Ruby first on `PATH`.
2. The repository root holds `.break-check.json`, or a runner of the repository's own. With neither, follow [The runner](#the-runner).

## Run it in your own context

Whoever wrote the code runs its breaks, in the same session: a fresh agent's starting context is most of what a break check costs. The runner prints one line per break: read those lines, not the test output.

Wait on the run itself: run it in the foreground with its timeout at the tool's maximum (Claude Code's Bash: 600000 ms), or start it in the tool's background mode and wait for the notice that it exited. A wait on a process name never ends: `pgrep -f break_check` matches the waiting loop itself and every other session's runner, and such loops have waited 16 hours on a run that took 10 minutes.

## The runner

Look for a committed runner (a `break_check` script its `AGENTS.md` or a README names) first: while a repository still keeps one, a committed runner of the repository's own wins, and `<runner>` below is that one, called as its `AGENTS.md` or README says.

Otherwise, `<runner>` is `ruby <this skill's base directory>/../../scripts/break_check.rb`, run from the repository root; the session shows the base directory when this skill loads. It reads the repository's profiles from `.break-check.json` at the root. Before changing the runner itself, read [contract.md](contract.md). `<runner> --help` lists its flags. `--partition N` is required by a profile whose `command` or `env`, or its server's, names `{partition}`, so its tests run beside other sessions': pick an N no other session uses. Run `--cold` to compare a server's verdicts with cold ones.

A profile with a `server` starts that warm test server once per run, and again after a death, a timeout, or a baseline or closing run that doesn't pass, and sends it each break's tests; [server.md](server.md) says how to write one, and how to use the ExUnit server this plugin ships.

A repository with more than one profile (such as the app's and a script folder's) runs `--uncovered` and its breaks once for each profile whose watched paths the change touches, naming it with `--profile`; `--stale` and `--table` run once, and `--stale --replay` runs once and replays each proof with the profile that made it.

A repository with neither gets `.break-check.json` before its first break, committed with `.breaks/` in its `.gitignore`. Write one profile per test suite, in the fields [contract.md's `.break-check.json`](contract.md#break-checkjson) gives, its patterns copied from what its tests really print: run one failing test and one that doesn't compile, and read the output. Each profile's check is one break of a branch that already has a test, run with `--profile <name>`: `caught` shows the profile reads its suite. Breaks go through the runner, since only it records a proof a later step or a review can read. The PR description's Break checks part, as `cadre:pr-description` gives it, comes from the runner's `--table` given the PR's base commit.

## After a task's tests are green

1. `<runner> --uncovered <the task's base commit>` lists the changed lines no fresh proof covers, under the profile's watched paths: each added line, and each deletion as `<file>:<line> | (deleted) <its first line>`, at the line now just after it. Read `git diff <the task's base commit>` only for branches outside those paths.
2. Write one break per branch on those lines into a breaks file under `.breaks/`, such as `.breaks/task-3.json`. A proof covers every line its `from` spans, so a line holding several branches (each value in a guard list) gets a break for each. A branch the change narrows only by deleting lines (a value dropped from a guard list, a clause a `(deleted)` line removes) gets a break too: its `from` taken from the line just above or below the deletion, its `to` the same lines with the deleted text put back.
3. `<runner> .breaks/task-3.json`. The runner checks every swap first and runs nothing on a miss, so let it do the checking.
4. For each `NOT CAUGHT`: write a test, add its file to the break's `tests` when it is not listed, then rerun the file: its `caught` line is the test failing on the break.

Done when the run exits 0, every added line `--uncovered` still lists holds no branch, every `(deleted)` one removes none, and each branch outside the watched paths has a fresh proof. Then commit: the ledger is git-ignored and stays in this worktree.

## Before the PR

In the worktree that holds the ledger (a scratch worktree has none):

1. `<runner> --stale --replay` reruns every stale proof and drops the gone ones, whose branches `--uncovered` then lists again, except a branch outside the watched paths: break it again from the `gone` line the replay printed.
2. `<runner> --uncovered <the PR's base commit>`, and `git diff <the PR's base commit>` for the branches outside the watched paths that `<runner> --table <the PR's base commit>` shows no fresh proof for; break those as in steps 2–4 of "After a task's tests are green". A test added to a test file leaves its proofs fresh; a test file edited any other way makes them stale: when `<runner> --stale` lists any, then run step 1 once more.
3. Each test that `git diff <the PR's base commit>` adds or changes is named in the Caught by of a fresh proof that `<runner> --table` prints. A test written after its branch was proven, such as one a review round adds, is not: put that branch's break in a breaks file with the test's file in `tests`, and run `<runner> --recheck <that file>`, which breaks it even though it is proven. Its `caught` line names the test. A test that no break catches proves nothing: fix it or delete it.
4. Once `--stale` ends with `0 stale`, the lines and branches of step 2 meet the Done line of "After a task's tests are green", and every test of step 3 is named, `<runner> --table <the PR's base commit>` prints the Break checks part of the PR description (`cadre:pr-description`), with this change's proofs only.

Done when the table is printed after the last break.

## Breaks

A breaks file is a JSON array, one object per branch:

```json
[{"name": "same second is not after", "file": "lib/cadre/source_control/change_requests.ex",
  "from": "DateTime.compare(head_committed_at, submitted_at) == :gt",
  "to": "DateTime.compare(head_committed_at, submitted_at) != :lt",
  "tests": ["test/cadre/source_control/change_requests_test.exs"]}]
```

- `name` is the branch's identity in its file: unique among the file's breaks, and refused while a fresh proof of another swap in that file holds it: a proof that is not fresh frees its name. A proof of the same swap never blocks it.
- `from` is the shortest text found exactly once in `file`, on one line unless the branch needs more: copy it from the `--uncovered` line, or for a `(deleted)` one from the line it names or the line just above the deleted lines.
- `to` is the smallest change to that one branch, one that still compiles: flip the condition, drop the guard value, delete the cast, swap the clause order. A break that raises, empties or replaces a body proves nothing: any test catches it.
- `tests` lists only the test files that cover the branch: the fewer, the faster.

## Results

A run prints one line per break once its verdict is final: the `proven` ones first, before any test runs, then chunk by chunk (the breaks that share one set of test files), a server's `caught` once its closing green run passes after its last chunk, what the server hands back to cold runs at the end, and then its other `NOT CAUGHT` and `doesn't compile`, which stand once a cold rerun of the first of each agrees. Then a summary line (`<n> caught, <n> not caught, <n> doesn't compile, <n> inconclusive`), one per profile on a replay:

| Line | Means | Do |
|---|---|---|
| `caught  <name>  ← <tests>` | a proof, now in the ledger | nothing |
| `proven  <name>  (fresh in the ledger)` | a fresh proof of this exact swap was already there; nothing ran | nothing |
| `NOT CAUGHT  <name>` | no test notices the break | follow step 4 of [After a task's tests are green](#after-a-tasks-tests-are-green); on a replay, put the proof's swap in a breaks file with the test files that now cover it |
| `doesn't compile  <name>` | not a valid break | write another break for that branch; on a replay the proof stays stale until it is proven again, and the new break may take its name |
| `inconclusive  <name>  (<reason>)` | a timeout, the infrastructure, another test run, or output the runner cannot read | rerun it |

`rechecking the server's NOT CAUGHT and doesn't compile cold: <name> is <verdict> on the server, <verdict> cold` means a cold rerun disagreed with the server, so every `NOT CAUGHT` and `doesn't compile` it gave reran cold: the lines printed are cold verdicts. The server is wrong: run `--cold` until it is fixed.

`server didn't start (<reason>): running cold` means the run went on with the profile's `command`: its verdicts hold, only slower. When it keeps printing, run the server by hand to see why, as [server.md](server.md) says, and fix it.

`--stale` prints `replayable <file>:<line> <name>` or `gone <file>:<line> <name>` per proof, then `<n> stale`, counting both. `--uncovered` prints `<file>:<line> | <text>` per added line and `<file>:<line> | (deleted) <its first line>` per deletion, then `<n> changed lines have no fresh proof`.

## Exit codes

- **0** every break was caught or already `proven`, or nothing is left.
- **1** something is left: a break not caught, one that doesn't compile or is inconclusive, a stale or gone proof listed, a line no proof covers, a gone proof dropped. A normal end of `--uncovered`, `--stale` and `--stale --replay`: read the lines.
- **2** the runner refused, and broke nothing more: no `.break-check.json` at the root or a bad one, an unknown profile, a `--partition` missing or not taken, a partition another break check holds (`partition <N> is held by another break check (<lock path>)`), a server that refuses before it is ready, a stale proof whose profile the file no longer has (break it again with `--profile`), Ruby older than 3.2, the lock is held, a swap missed, a bad breaks file, tests red before their breaks (the proofs already recorded stay: the earlier chunks', and on a replay of several profiles, the earlier profiles'), a bad command line, a path git quotes in the diff (one holding `"`, `\` or a control character), an unexpected error.
- **3** a file could not be restored, or changed while it held a break. The message names the journal entry that holds the original. When the file differs from the original only by the break, put the original back; when someone edited it meanwhile, undo the break by hand and keep their edit. Then delete the entry, or every command exits 3 again.

## The ledger

`.breaks/ledger.jsonl`, git-ignored, one JSON object per line, one line per proof:

```json
{"name": "same second is not after", "file": "lib/cadre/source_control/change_requests.ex", "line": 42,
 "from": "DateTime.compare(head_committed_at, submitted_at) == :gt", "to": "DateTime.compare(head_committed_at, submitted_at) != :lt",
 "tests_failed": ["test a commit in the same second is not after the review (Cadre.SourceControl.ChangeRequestsTest)"],
 "hashes": {"lib/cadre/source_control/change_requests.ex": "<sha256>", "test/cadre/source_control/change_requests_test.exs": "<sha256>"},
 "profile": "exunit"}
```

`line` is where `from` was when the break ran. `hashes` holds the SHA-256 of `file` and of each test file, which tells fresh from stale; `.breaks/snapshots/` keeps a copy of each test file as its proof ran it, named by that hash, so a test file that only gained lines leaves the proof fresh. `profile` names the profile that ran the break; a line without one reads as the file's `default` profile. A newer proof replaces the one with the same swap in the same file, and one with the same `file` and name that is not fresh.

A proof **belongs** to a change when its `from` spans a line the change adds or changes, or sits on the line just above or below a line it deletes. `<runner> --table <base>` prints the fresh proofs that belong to the change since `<base>`, and `<runner> --table` every fresh proof in this worktree, in this shape, `|` escaped as `\|`, a newline as `⏎`, and a swap that holds a backtick fenced with more backticks than it holds:

```markdown
<details><summary>Break checks (1)</summary>

| Branch | Swap | Caught by |
|---|---|---|
| lib/cadre/source_control/change_requests.ex:42 | `DateTime.compare(head_committed_at, submitted_at) == :gt` → `DateTime.compare(head_committed_at, submitted_at) != :lt` | test a commit in the same second is not after the review (Cadre.SourceControl.ChangeRequestsTest) |

</details>
```
