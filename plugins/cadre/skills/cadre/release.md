# Release a mobile build

Cadre releases nothing: a build reaches the stores through the repo's own pipeline. Cadre reads each build from the stores, and finds the commit it was made from through its git tag. Staging and production builds go to the same store app, so only the tag tells cadre which one a build is.

## A build's tag

- A production build takes `prod-v<version>-<build>`, and a staging build `stg-v<version>-<build>` (`prod-v1.8.15-6188`).
- `<version>` and `<build>` are the app's `version: <version>+<build>` line in `pubspec.yaml`, at the commit the build is made from.
- The tag sits on that commit.

## Release a build

Cadre's Release menu starts here, its first line naming "a production build" or "a staging build". Its `Cadre organization: <slug>.` line sets the session's organization, as "Before you start" in [SKILL.md](SKILL.md) says. When the person asks in their own words and names neither, ask the person which.

The prompt names the repo, as `<app> of <repo>` or `<repo>`: when the checkout is another repo, as "Which repo" in [code-host.md](code-host.md) says, ask the person where that repo's checkout is, and work there. Remove the release worktree when the release starts again from step 1 or stops. A question to the person pauses the release, and the release worktree stays for their answer.

1. Run `git fetch origin`. The build is made from the tip of the default branch, `<default>`, found as "The default branch" in [code-host.md](code-host.md) says.
2. Read the `version:` line of `git show origin/<default>:pubspec.yaml`, the build tags with `git ls-remote --tags --refs origin 'prod-v*' 'stg-v*'`, each tag's build number its last `-<build>`, and each store's `public_build` in `cadre repo show <repo> --json`.
3. Choose the next version and build. The build number is one above the highest in step 2: pubspec's, the tags' and the stores'. The version stays pubspec's when it is above every store's public version (a store whose `public_build` or `public_build.version` is `null` has none); otherwise it is the highest public version with its patch plus one, since a store takes no new build of a version it has released.
4. Ask the person to confirm `<version>+<build>`, the commit `chore: bump version to <version>+<build>` pushed to `<default>` (it may start CI there), and the tag, named as "A build's tag" says. Push nothing before they say yes. When they decline, stop. When they name another version or build, fill the part they left from step 3, and take `<version>+<build>` when it is `<digits>.<digits>.<digits>+<digits>`, its build is above the highest in step 2, and its version is above every store's public version; otherwise say which it fails and ask again.
5. Run `mktemp -d`, then `git worktree add --detach <tmp>/release origin/<default>`, so the person's branch and uncommitted work stay as they are, and run the git commands of this step and step 6 with `git -C <tmp>/release`. In it, set `version: <version>+<build>` in `pubspec.yaml`, commit only that file as `chore: bump version to <version>+<build>`, and run `git push origin HEAD:<default>`, never with `--force`.
   - Refused as not a fast-forward: `<default>` moved: start again from step 1.
   - Refused by branch protection: tell the person, and on their yes run `git push origin HEAD:refs/heads/release-<version>-<build>` and open a pull request from it into `<default>`, titled as the commit, as "Changing a pull request" in [code-host.md](code-host.md) says. Then ask the person to say when it is merged, then run `git fetch origin` and take the commit `git log origin/<default> --format=%H -G'^version: <version>\+<build>$' -- pubspec.yaml | tail -n 1` prints: a squash merge changes its SHA. When it prints nothing, tell the person and stop.
   - Any other refusal: tell the person what it printed, and stop.
6. Tag that commit by its full SHA and push the tag: `git tag <tag> <commit> && git push origin <tag>`. When the tag exists on the remote, that build number is taken: start again from step 1. Any other refusal: tell the person what it printed, and stop. Never move or delete a tag.
7. Start the build from the tag, as the repo's root `AGENTS.md` says. A build this machine makes runs in the release worktree, checked out at the tag first: `git -C <tmp>/release checkout --detach <tag>`. A build CI makes starts from the tag alone. When `AGENTS.md` says nothing about releases, leave the build to the person, naming the tag.
8. Once a build this machine makes has finished, CI's has started, or the build is left to the person, remove the release worktree. Report the tag, and that cadre shows the build on the app's card within 15 minutes of a store listing it: a production build by store, a staging build marked Staging, for tests only. When a store refuses the build, for its number or its version, the tag stays and its number is spent: tell the person what the store said; a new release starts again from step 1.

## Tag a build cadre shows untagged

Cadre's card for the app names each untagged build (`1.8.19 (6197)`) and the tags it could take.

1. Read `cadre repo show <repo> --json`, and each of the app's stores' `public_build`:
   - When `public_build` is `null`, the store has no public build yet: there is nothing to tag.
   - When `public_build.tag` names a tag, the build is tagged.
   - When it is `null`, the build is untagged. A public build is a production build. Its version and build are that store's `public_build` (its `version` and `build_number`). When `version` is `null` (Google Play gives none), take the version from the build's commit, found in step 3.
2. A build out for tests, in review, or approved and not released is on the card alone: `cadre repo show` lists only public builds. Ask the person whether it is staging or production.
3. Find the commit: `git log --all -G'^version: .*\+<build>$' --format='%h %s' -- pubspec.yaml` lists, newest first, the commit that bumped past that build, once there is one, and the commit that set it. The build was made from the one that set it or a commit between the two. Ask the person to confirm the commit, since cadre has no commit for an untagged build.
4. Give the person the tag, named as "A build's tag" says, and this command, for them to run in a checkout of that repo: `git tag <tag> <commit> && git push origin <tag>`. The person runs it, never you.
