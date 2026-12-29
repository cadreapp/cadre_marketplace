# Cadre is ready for customers 31: A milestone started in the wrong repo stops and says where to go

> Tracked in Cadre as `ready-for-customers/31`. Implement it with the `cadre:cadre` skill ("start milestone ready-for-customers/31"), which plans it and links its pull request to the milestone.

**After:** nothing. It matters more once `ready-for-customers/30` is live, whose Start step 2 opens a milestone's later repos. **Live before opening:** yes: a customer who never ran `cadre link` meets it on their first milestone with two repos.

## Why

Cadre's Start button opens Claude Code on a prompt whose last line is `Work in the <repo> repo.` When the person never ran `cadre link` in that repo, the link carries no folder, and Claude Desktop opens the last one it was in, often the milestone's first repo. "Start a milestone" accepts any checkout that is one of the milestone's repos and never reads that last line.

Ten fresh agents got Start step 2's prompt in the first repo, already deployed. Two took ownership of the milestone before they noticed. Several searched the home folder for the other checkout or tried to clone it. None named `cadre link`.

## Delivers

| The session | Today | After |
|---|---|---|
| Started by the prompt, in another repo than its last line names | goes on, or stops late, by chance | names both repos, says to start a session in that repo's checkout and to run `cadre link` there, and stops: no claim, no worktree |
| Started by the prompt, in the repo it names | starts | the same |
| Started in the person's own words | starts in any of the milestone's repos | the same |
| In a repo the milestone doesn't have, in the person's own words | names the milestone's repos and stops | the same |

- Only the prompt's own last line counts: a title or a spec inside the prompt can quote the sentence.
- Which repo the checkout is stays decided by "Which repo" in `code-host.md`.

## Deployable alone

Yes: the prompt already ends with that line on every version of Cadre that has the Start button.

## Consumers

None must change. Cadre's prompt, the `cadre` command and the other skills stay as they are.

## Code files

- cadre_marketplace: `plugins/cadre/skills/cadre/milestone.md`. The version bump touches `plugin.json` and `marketplace.json`; the checks are in `plugin_test.rb`.

## Tests

- `plugin_test.rb` holds the wording and its place before the design check and the claim.
- Fresh agents on a two-repo milestone: in the wrong repo each stops before the claim and says where to go; in the right repo, in their own words, and with a spec that quotes the sentence, each carries on.
