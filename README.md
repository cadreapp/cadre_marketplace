# cadre_marketplace

Claude Code plugins (marketplace name: `cadre`): cadre runs [Cadre](https://www.usecadre.app), which shows where every milestone stands, on every repo, in deploy order; engineering-review reviews code, and security-audit is its security layer.

## Use it

```
/plugin marketplace add anthropics/claude-plugins-official
/plugin marketplace add cadreapp/cadre_marketplace
/plugin install cadre@cadre
```

Skip the first line when `claude-plugins-official` is already added. cadre's skills need superpowers 7.0 or later.

Or commit them to a repo's `.claude/settings.json` so the whole team gets them automatically.

## Plugins

- **cadre** — runs Cadre from Claude Code: it starts milestones and links their pull requests, connects repos to where they deploy or release, deploys them and writes Skills tables. [`cadre:brainstorming`](plugins/cadre/skills/brainstorming/SKILL.md) brainstorms a feature into a Cadre project; [`cadre:writing-plans`](plugins/cadre/skills/writing-plans/SKILL.md) plans a milestone's pull request; [`cadre:pr-description`](plugins/cadre/skills/pr-description/SKILL.md) sets the standard for PR descriptions. It installs the `cadre` CLI and signs you in; cadre installs `superpowers` from `claude-plugins-official` with it. [The skill](plugins/cadre/skills/cadre/SKILL.md).
- **engineering-review** — language-agnostic engineering principles, `break-check`, which proves each branch a change adds or changes has a test, `docs-pages` (the contract for `docs/` pages: diagrams, tables and short captions), and `review-companion`, which reviews a change in any language and writes a report for the human reviewer, who decides. The review loads the skills the repository's `AGENTS.md` Skills table lists, runs the repository's tests and checks, and runs Cloudflare's `security-audit` skill as its security layer. Installing it installs `security-audit` and `cadre`, whose `cadre:pr-description` the review checks PR titles and descriptions against. Start a review with `/engineering-review:review-companion`.
- **security-audit** — Cloudflare's [security-audit skill](https://github.com/cloudflare/security-audit-skill), pinned to one commit.

On a milestone's branch, cadre records which skills load, and engineering-review records whether a review found each one followed. Both records stay on your computer.

## Development

To run the checks, follow "Checks" in [AGENTS.md](AGENTS.md). To release a plugin, follow "Release" in [AGENTS.md](AGENTS.md).
