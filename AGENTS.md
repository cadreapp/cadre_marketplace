# cadre_marketplace

## Checks

Before a commit, run each, and commit once every one passes:

- `LANG=en_US.UTF-8 ruby plugins/cadre/test/plugin_test.rb`. Without `LANG` it dies with "invalid byte sequence in US-ASCII".
- `python3 -m unittest discover -s plugins/engineering-review/scripts -p 'test_*.py'`
- `python3 plugins/engineering-review/scripts/check_plugin.py plugin plugins/engineering-review`
- `ruby test/check_version_bumps_test.rb`
- `ruby test/next_release_test.rb`
- `ruby plugins/engineering-review/scripts/test_break_check/all.rb`
- `LANG=en_US.UTF-8 mise exec elixir@1.20.4-otp-29 erlang@29.0.6 -- ruby plugins/engineering-review/scripts/test_break_server/exunit/all.rb`. The ExUnit server's tests need Elixir 1.20, and the marketplace pins none.

Every break-check command on the runner's own code runs this checkout's runner in place of the installed plugin's: `ruby plugins/engineering-review/scripts/break_check.rb`.

`plugin_test.rb` and `test_check_plugin.py` pin their plugin's exact wording: change the test first, watch it go red, then the text.

## Release

Every merge to `main` is a release: a pull request that changes `plugins/<name>/` bumps that plugin's version. The Release workflow then publishes a GitHub release tagged `YYYY.MM.DD.N`, which Cadre reads as this repo's deploy.

- cadre: in `plugins/cadre/.claude-plugin/plugin.json`, in `.claude-plugin/marketplace.json` and in `test_marketplace_lists_cadre_at_the_plugin_version`.
- engineering-review: in `plugins/engineering-review/.claude-plugin/plugin.json` and in `.claude-plugin/marketplace.json`.

## Skills

| Skill | When | Install |
| --- | --- | --- |
| `mattpocock-skills:writing-for-agents` | writing or editing agent instructions: skills, agents, AGENTS.md, CLAUDE.md | `claude plugin install mattpocock-skills@claude-plugins-official` |
| `superpowers:writing-skills` | writing or editing a skill | `claude plugin install superpowers@claude-plugins-official` |
| `engineering-review:engineering-principles` | writing or reviewing any code: scripts, hooks, tests | `claude plugin install engineering-review@cadre` |
| `engineering-review:break-check` | adding or changing a branch, and before a PR | `claude plugin install engineering-review@cadre` |
| `security-audit:security-audit` | hooks, scripts that run commands, secrets or anything security-sensitive | `claude plugin install security-audit@cadre` |
| `mattpocock-skills:tdd` | writing a test before the code | `claude plugin install mattpocock-skills@claude-plugins-official` |

Load each skill whose When fits the work before starting it, and name them in every subagent brief. Where `superpowers:writing-skills` and `mattpocock-skills:writing-for-agents` disagree, `mattpocock-skills:writing-for-agents` wins.

The cadre skill's description starts with `Cadre`.

For a row naming a plugin skill, enable its plugin under `enabledPlugins` in `.claude/settings.json`. `.claude/settings.json` enables the published `@cadre` plugins, not this checkout's `plugins/`.
