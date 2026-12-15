# Release a mobile build

Cadre releases nothing: a build reaches the stores through the repo's own pipeline. Cadre reads each build from the stores, and finds the commit it was made from through its git tag. Staging and production builds go to the same store app, so only the tag tells cadre which one a build is.

## A build's tag

- A production build takes `prod-v<version>-<build>`, and a staging build `stg-v<version>-<build>` (`prod-v1.8.15-6188`).
- `<version>` and `<build>` are the app's `version: <version>+<build>` line in `pubspec.yaml`, at the commit the build is made from.
- The tag sits on that commit. Give the person the tag and this command, for them to run in a checkout of that repo: `git tag <tag> <commit> && git push origin <tag>`. The person runs it, never you.

## Release a build

1. Ask the person whether the build is staging or production, and which commit it is made from. Run `git fetch origin` and pin that commit by its full SHA, so the tag and the build name the same commit.
2. Read its version and build: the `version:` line of `git show <commit>:pubspec.yaml`. When it isn't the version the person named, tell them before going on.
3. Check that the build number is new: `git ls-remote --tags origin '*-<build>'` lists no tag. When it lists one, that build number is taken: tell the person, who bumps `version:` in `pubspec.yaml`, and start again from step 1 with the commit that bumps it.
4. Have the person tag the commit, as "A build's tag" says, before the build starts: cadre then knows the build from the moment a store lists it.
5. Start the build as the repo's root `AGENTS.md` says. When it says nothing about releases, ask the person how the app is built and uploaded, and leave the build to them.
6. Report the tag, and that cadre shows the build on the app's card within 15 minutes of a store listing it: a production build by store, a staging build in a section marked Staging, for tests only.

## Tag a build cadre shows untagged

Cadre's card for the app names each untagged build (`1.8.19 (6197)`) and the tags it could take.

1. Read `cadre repo show <repo> --json`, and each of the app's stores' `public_build`:
   - When `public_build` is `null`, the store has no public build yet: there is nothing to tag.
   - When `public_build.tag` names a tag, the build is tagged.
   - When it is `null`, the build is untagged. A public build is a production build. Its version and build are that store's `public_build` (its `version` and `build_number`). When `version` is `null` (Google Play gives none), take the version from the build's commit, found in step 3.
2. A build out for tests, in review, or approved and not released is on the card alone: `cadre repo show` lists only public builds. Ask the person whether it is staging or production.
3. Find the commit: `git log --all -G'^version: .*\+<build>$' --format='%h %s' -- pubspec.yaml` lists, newest first, the commit that bumped past that build, once there is one, and the commit that set it. The build was made from the one that set it or a commit between the two. Ask the person to confirm the commit, since cadre has no commit for an untagged build.
4. Have the person tag that commit, as "A build's tag" says.
