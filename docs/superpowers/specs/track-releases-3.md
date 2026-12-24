# Track releases 3: Releases on GitLab and Forgejo are tracked

> Tracked in Cadre as `track-releases/3`. Implement it with the `cadre:cadre` skill ("start milestone track-releases/3"), which plans it and links its pull request to the milestone.

Feature spec: `docs/superpowers/specs/2026-12-14-track-releases-design.md` in cadre.

## This milestone

- **Delivers:** the same tracking, with the same labels, for repos on GitLab and Forgejo.
- **Deployable alone:** GitLab and Forgejo start exporting `release_after/2`, which lifts the set-time refusal for them; GitHub targets are untouched. A rollback refuses new GitLab or Forgejo `releases` targets again and leaves any set meanwhile untracked, losing no data.
- **Consumers:** cadre deploys first; cadre_marketplace's `connect.md` then drops the refusal for GitLab and Forgejo. cadre_cli: none.
- **Code files:** ~4: `lib/cadre/source_control/hosts/gitlab.ex`, `lib/cadre/source_control/hosts/gitlab/repository.ex`, `lib/cadre/source_control/hosts/forgejo.ex`, `lib/cadre/source_control/hosts/forgejo/repository.ex`.

## Reading releases

- GitLab and Forgejo implement the optional `Host` callback GitHub already has since track-releases/2, `release_after(Credentials.t(), tag)`. Over the host's published releases that aren't drafts or pre-releases, ordered by publication time (two published at once keep the host's order), skipping any whose tag names no commit, it answers:
  - the oldest published after `tag`;
  - with none, the release of `tag` itself, its commit read again, so a tag re-created on another commit records again;
  - with `tag` `nil` (no deploy yet) or no longer published (deleted, demoted), the newest;
  - `nil` when no published release has a commit, or the host's usual errors.
- Each answers a `Cadre.SourceControl.Release` (tag, commit SHA, published time), resolving the tag's commit its own way (an annotated tag is peeled), on the host's first page of releases, as GitHub does.
  - Forgejo: `GET /repos/{owner}/{repo}/releases?draft=false&pre-release=false`.
  - GitLab: `GET /projects/:id/releases?order_by=released_at&sort=desc`, dropping `upcoming_release` and any tag with a semver pre-release suffix (`v1.2.0-rc.1`) *(my call: GitLab has no pre-release flag)*.
  - Any tag name counts *(my call: no `v*` filter)*.
- A host whose adapter doesn't export `release_after/2` can't take a `releases` target: `SetTarget` refuses it at set time with "cadre can't read releases on <host> yet" (`Host.reads_releases?/1`). Exporting it lifts the refusal.
- Nothing else changes: `CheckReleases` records one release per check, the first with no build label, as track-releases/2 built it, and the labels, the Apps page and the release queue follow.
- A deleted or demoted release makes an older one newest: its PRs move back to Merged through the existing rollback path. So does a hotfix release cut from an older branch, whose commit lacks newer PRs. Both are intended.
