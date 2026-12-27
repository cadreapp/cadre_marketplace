---
name: cadre
description: Cadre CLI. Use when asked to create, read, change or drop a Cadre project, milestone or spec, or draw its design canvas; start a milestone ("start milestone slug/n"), implement a Cadre-tracked spec or plan or link its pull request; connect a repo or mobile app to where it deploys or releases, rename its app, or ask where; deploy a Fly or Vercel repo, `cadre link` its checkout, release or tag a mobile build, tick a Before deploying item, or ask what can deploy or what's next on a Cadre project; write a repo's Skills table; or sign in to Cadre.
---

# Cadre

To write a repo's Skills table, go straight to [skills.md](skills.md): it runs no `cadre` command.

## Before you start

Run `gh auth status`. When it fails, tell the person to run `gh auth login`, and stop.

The session's organization is the one a launch prompt's `Cadre organization: <slug>.` line names, or the one the person names. Pass `--org <slug>` to every `cadre` command for the rest of the session.

## Install or update the CLI

Run `cadre version`.

- When the command is missing, run:

  ```bash
  mkdir -p ~/.local/bin
  gh release download -R cadreapp/cadre_cli --pattern "cadre_$(uname -s)_$(uname -m).tar.gz" -O - | tar -xz -C ~/.local/bin cadre
  ```

- When it reports a version below `0.34.1`, run `cadre upgrade`: it prints `Upgraded cadre from <old> to <new>.`

When either fails, run this download instead:

```bash
curl -fsSL https://github.com/cadreapp/cadre_cli/releases/latest/download/cadre_$(uname -s)_$(uname -m).tar.gz | tar -xz -C ~/.local/bin cadre
```

When that fails too, tell the person what it printed, and stop.

After a download or an upgrade, run `cadre version` again. When the command is missing, `~/.local/bin` is not on the person's `PATH`: tell them to add it, and stop.

## Sign in

Run `cadre whoami --json`, with `--org <slug>` once the session has an organization. It succeeds when the exit code is 0 and the JSON holds an `email`.

- `Not signed in. Run cadre login.`, `No login for <slug> on this computer. Run cadre login --org <slug>.` or `Your login to <url> no longer works. Run cadre login.`: run the command the line names:
  1. Run it in the background (Bash `run_in_background`): it waits up to 10 minutes for the person to click **Allow**.
  2. Read its first two output lines, `Opening <uri> in your browser.` and `Check that the page shows this code: <code>`, and tell the person the URL and the code: they check that the page shows that code, pick the organization if the page asks, then click **Allow**.
  3. Wait for the command to exit and read `Signed in to <Name> (<host>) as <email>.`
- `Your key for <slug> is no longer valid. Run cadre login --org <slug>, or cadre logout --org <slug> to drop it.`: run `cadre login --org <slug>` as above.
- `CADRE_API_KEY is not a valid key for <slug>. …`: tell the person the line, and stop.
- A line ending `Add --org <slug> to say which organization.`: run `cadre orgs --json` and ask the person which of its `logins` to use: that `organization` becomes the session's organization. Then start this section again.
- A line followed by `Run cadre logout to remove it.`: tell the person the first line. After `Could not reach <url> to update your login: …`, ask them whether to try again or to drop the login, whose key stays valid on the server; otherwise drop it. To drop it, run `cadre logout` without `--org`, which refuses it. Then start this section again.
- Any other output from `cadre whoami` or `cadre login`: tell the person what it printed, and stop.

Run `cadre login --org <slug>` only when the person, a launch prompt or a `cadre` line names the organization, and never ask for a URL. `cadre login` stores the key itself; a key made on the Keys page goes in CI or a Claude cloud environment, never in the chat.

## What to read next

Read the file that holds what the person asked for, and follow it:

- [project.md](project.md): create a project; change or reorder a project or its milestones; drop (archive) or bring back a project; show, write or update a milestone's spec; link a milestone to its design; draw a project's canvas. It holds the limits of every field.
- [milestone.md](milestone.md): start a milestone; implement a spec or plan tracked in Cadre; link a pull request to a milestone.
- [connect.md](connect.md): connect a repo to its Fly app, its Vercel project, its mobile app's stores or its releases, or one that reports its own deploys; record a host cadre can't read; remove an app; rename an app; connect or disconnect a Fly org, a Vercel team or a store's key; say where a repo deploys, or a mobile app's public build.
- [deploy.md](deploy.md): deploy a repo that runs on Fly or Vercel; remember where a repo's checkout is for cadre's Deploy button (`cadre link`); tick a Before deploying item; answer what can deploy and what's next on a project.
- [release.md](release.md): release a mobile app's build, for tests or to the public; tag a build cadre shows with no tag.
- [skills.md](skills.md): read and check a repo's Skills table when `cadre:writing-plans` plans; "Write this repo's Skills table", or draft one when the repo has none.

Before writing, checking or editing a pull request's title or description, load `cadre:pr-description`: it holds the `Cadre:` line and `## Before deploying` rules.

`canvas.md` and `design_link.rb` belong to project.md, which says when it needs each; `skills_table.rb` belongs to skills.md.

For a command's flags, run `cadre help <command>`: these files only say when to pass one.

When a `cadre` command prints a line "Sign in" names, answer it as "Sign in" says, then run that command again. When `cadre` refuses with a line no file names, tell the person what it printed and stop. When that line lists the valid names, ask the person which one, and run the command again with it.
