# Connect a repo to where it deploys

When the person asks to connect a repo to where it deploys ("connect `<repo>` to its Fly app"), or where a repo deploys ("where does `<repo>` deploy?"), with `<repo>` a bare repo name as in a project:

1. Read the repo's targets: `cadre repo show <repo> --json`, as "A target's fields" says. Answer "where does it deploy?" or "where does it release?" from these fields, and for a mobile app "which build is public?" from `stores`.

Then, by what was asked:

- To connect an app, follow the one section for where it runs: "A Fly app", "A Vercel app", "A mobile app", "Releases on the code host", "An app that reports its own deploys" or "Any other host". When the repo already has that app, "Set an app again" applies too.
- To take an app off, whatever its platform, follow "Remove an app".
- To rename an app, follow "Rename an app".
- To connect or disconnect a Fly org, a Vercel team or a store's key, follow the section of that name under its platform.

## A Fly app

1. Each app has its own config file and status URL, so ask the person for both for each app, the status URL as "Status URLs" says. A config file other than `fly.production.toml` or `fly.toml` is passed as `--fly-config <file>`.
2. When the repo already has an app and the person names another Fly app, ask whether that is a further app or a move: `--fly-app` alone adds a further app, and a move passes `--name <existing>`, the name of the app that moves, with its new `--fly-app`.
3. Run `cadre repo set <repo> --fly-app <app> --json`, with `--fly-config <file>` and `--status-url <url>` when the app has them, and with `--name <app>` when a milestone step names the app other than its Fly app.
4. After a set without `--name`, read `cadre repo show <repo> --json` again: when the repo now has two or more Fly apps, name them to the person, so an app added by mistake can be unset and the move made with `--name <existing>`.
5. Report the target the JSON body holds.

### Connect a Fly org

Cadre reads Fly with one read-only token per Fly org, kept on its server for the whole team.

1. Ask the person first, naming the org.
2. Once they agree, run:

   ```bash
   fly tokens create readonly -o <org> -n cadre | cadre fly org add <org> --json
   ```

   The token goes through the pipe, unseen, as "Tokens and keys" says. When the person already has a token, they add it themselves: `cadre fly org add <org>` in their own terminal asks for it without showing it.
3. Report the org's `name` and the `apps` field, how many apps its token reads, then set the target that was waiting for it.

When `fly` is missing or not signed in, it makes no token and cadre prints `No token given. Pipe it in, or type it when asked.`: tell the person to install `fly` or run `fly auth login`, then run the pipe again.

`cadre fly org remove <org> --json` disconnects an org, once the person confirms.

## A Vercel app

Once for each app of the repo:

1. Ask the person for the app's Vercel project ID, a short name for it, its folder in the repo and its status URL, as "Status URLs" says.
2. Run `cadre repo set <repo> --vercel-project <id> --name <app> --vercel-dir <folder> --json`, with `--status-url <url>`, no status flag or `--no-status-url`, as "Status URLs" says for Vercel.
3. Read the answer's `status_url` as "Status URLs" says for Vercel.

`cadre deploy <repo>` deploys it, as [deploy.md](deploy.md) says.

### Connect a Vercel team

Cadre reads Vercel with one team-scoped token per Vercel team, kept on its server for the whole team. `vercel tokens add` can only make a token for the whole account, so the person makes a team-scoped one in the dashboard and adds it themselves, as "Tokens and keys" says.

1. Name the team to the person and tell them to make a team-scoped token in Vercel's dashboard (open Account Settings, then Tokens, and create a token scoped to the team), and to run `cadre vercel team add <team>` in their own terminal, where it asks for the token without showing it.
2. Once they say it is added, set the app that was waiting for it.

`cadre vercel team remove <team> --json` disconnects a team, once the person confirms.

## A mobile app

A mobile app is connected to one store or both.

1. Ask the person for the App Store app's Apple ID, the number in its App Store Connect address (`6443635924`), and for the Google Play package name (`com.example.app`).
2. Run `cadre repo set <repo> --app-store-app <id> --play-package <name> --json`, with one store's flag alone when the app has only that store, and with `--name <app>` when the repo has more than one app.
3. Report the stores the JSON body holds, each with the key or account that reads it, and that cadre shows each store's public build on its Apps page within 15 minutes.
4. Once the app is connected, tell the person that cadre reads the git tag of each build, then tag each store's public build as "Tag a build cadre shows untagged" in [release.md](release.md) says.

### Connect a store's key

1. Tell the person to run, in their own terminal and following cadre's Setup page (`/setup`), `cadre app-store key add <key-id> --issuer <issuer-id>`, which asks for the key's `.p8` file, or `cadre google-play account add`, which asks for the service account's JSON key file. The key file stays with them, as "Tokens and keys" says.
2. Once they say it is added, set the app that was waiting for it.
3. When the new key replaces an App Store Connect key, set again each app the old key read, as "Set an app again" says, so it takes the new key. The old key stays connected until then. A Google Play account added again with a new JSON key keeps its apps.

`cadre app-store key remove <key-id> --json` and `cadre google-play account remove <email> --json` disconnect a key or an account, once the person confirms.

## Releases on the code host

A repo that ships as releases on its code host, such as a CLI whose CI publishes a binary for each tag, has no server and no account to connect. cadre reads releases on GitHub, GitLab and Forgejo.

1. Run `cadre repo set <repo> --platform releases --json`. The app takes the repo's name; when a milestone step names it otherwise, rename it as "Rename an app" says.
2. Report the target the JSON body holds, and that cadre tracks the newest published release that isn't a pre-release. On GitLab, which has no pre-release flag, the tag decides: a semver suffix makes it one, `v1.2.3-hotfix` as much as `v1.2.0-rc.1`. Each merged PR reads Deployed once a release holds it, and the later steps of its milestone wait for that release: a PR already merged but in no release makes those later steps read Blocked until the next release.

## An app that reports its own deploys

An app on the team's own hardware, or on a host cadre can't read, tells cadre which commit it runs: its deploy makes one call, with a token of its own.

1. Ask the person for the app's name, its status URL as "Status URLs" says, and how it deploys to production, a pipeline or a script someone runs.
2. Run `cadre repo set <repo> --platform webhook --name <app> --json`, with `--status-url <url>` when it has one. When the repo has a target named after that host, such as `render`, remove it with `cadre repo unset <repo> --platform render --json`, once the person confirms: left there, the repo has two apps.
3. Add the call to the pipeline, as the last step of the production deploy, after any check that the app runs. `<url>` is the one `cadre whoami --json` prints:

   ```bash
   curl --fail-with-body --retry 3 --max-time 30 \
     '<url>/api/repositories/<repo>/apps/<app>/deploys' \
     -H "Authorization: Bearer $CADRE_DEPLOY_TOKEN" \
     -d commit="$(git rev-parse HEAD)"
   ```

   - `CADRE_DEPLOY_TOKEN` comes from the pipeline's secrets. In a script someone runs, the call comes last, and the token from that machine's environment or a git-ignored file, never a tracked one.
   - When the repo has another app that reports its own deploys, name this app's secret apart, such as `CADRE_DEPLOY_TOKEN_WEB`, and tell the person that name: `cadre repo token` prints `CADRE_DEPLOY_TOKEN`.
   - `--fail-with-body` needs curl 7.76 or later: check a self-hosted runner's.
   - It sends the commit deployed, in full: name that commit in place of `HEAD` when the checkout is on another.
   - Set the pipeline so that one deploy of the repo runs at a time (`concurrency` in GitHub Actions): the last report wins, so two that overlap can read as a rollback.
4. Ask the person to run `cadre repo token <repo> --name <app>` in a terminal outside this session, where it prints the token once, and to save it as the secret the call reads, before the call merges, as "Tokens and keys" says. The call it prints is already in place: only the token is theirs to add.
5. Tell the person that the app reads as not tracked, and blocks nothing, until its first report. From then on a merged PR reads Deployed once a report holds it, and later steps of a milestone wait for it.

When the call fails, the pipeline's step goes red with cadre's answer; the app is deployed all the same, and running the failed job again repairs it. By answer:

- `401`: look for the app in `cadre repo show <repo> --json`. When it is gone, take the call out. Otherwise the token is missing, was replaced, or whoever made it left the organization: the person makes a new one with `cadre repo token`.
- `403` `wrong_app`: the token isn't for the app the address names: check `<repo>` and `<app>` against `cadre repo show`, then that the secret holds this app's token.
- `422` at `commit`: the commit isn't a full SHA, or the code host doesn't know it: push the commit first.
- `429` or `503`: wait, as long as `retry-after` says when the answer has one, then run the job again.

## Any other host

When the app's deploy can't make that call, `cadre repo set <repo> --platform <name> --json` records its host, and it shows as not tracked. `cadre repo unset <repo> --platform <name> --json` removes it.

## Remove an app

`cadre repo unset <repo> --name <app> --json` removes any app, whatever its platform, once the person confirms. The app's recorded deploys go with it. So does a reporting app's token: take its call out of its deploy too, or every deploy from then on ends in a `401`.

## Rename an app

`cadre repo rename <repo> <app> <new-name> --json` renames an app in Cadre, once the person confirms. It keeps the app's deploys, PRs and steps, and the old name becomes a former name: `Cadre:` lines, `cadre pr link --app` and `cadre deploy --app` that use it still find the app. `<app>` may be its name, a former name, or its Fly app or Vercel project. It renames nothing on Fly or Vercel. Report the `name` and `former_names` of the JSON body.

## Set an app again

Setting an app again (the same name) replaces its settings, so every one of them is passed again:

1. Read what is there before setting it: the target's `settings` and its `status_url`, in `cadre repo show <repo> --json`.
2. Carry them over, passing each again with what changes:
   - **Fly:** every flag `cadre help repo set` says a set replaces.
   - **Vercel:** `--vercel-dir` and `--status-url` again. A status URL left out is replaced by the production domain when it answers, and removed otherwise. A Vercel target whose `status_url` is `null` keeps none only with `--no-status-url`, so ask the person whether it should stay unmonitored or take the default.
   - **An app that reports its own deploys:** `--name`, and `--status-url` when it has one. Its token stays as it is.
   - **Mobile:** setting the app again replaces its stores. Pass both each time for an app on both stores, and the one it has for an app on one. A store left out is taken off.

## Status URLs

Every app with a server takes a status URL: on Fly, on Vercel, and one that reports its own deploys. Ask the person for it: a full `https` address that answers 2xx when the app really runs, such as `https://api.example.com/status`. Cadre checks it every 2 minutes, and a PR goes Live once it answers.

- **Fly.** A Fly app with health checks in its `fly.toml` goes Live without one, but a status URL can check what matters, such as the database. With neither, the app isn't monitored and its PRs stop at Deployed. An app that stops when idle should leave it out.
- **Vercel.** The address answers 2xx without redirecting, with a health path when the app has one. When the person has none, leave both status flags out: cadre takes the project's production domain when `https://<domain>/` answers. The answer's `status_url` says which URL it kept (or `null`), and when it kept none `status_url_note` says why, such as `app.example.com answers 302, so pass --status-url`. Give the person the note and ask for a URL that answers, such as the login page a home page redirects to. Pass `--no-status-url` only when the person wants the app not monitored.
- **An app that reports its own deploys.** It has no default: without a status URL it isn't monitored, and its PRs stop at Deployed.
- **Mobile and releases.** A mobile app and a repo's releases have no server and take no status URL: cadre refuses `--status-url` for them.

## Tokens and keys

A token or key reaches cadre without passing through Claude Code, in one of two ways:

- the person gives it to cadre in their own terminal, where `cadre fly org add`, `cadre vercel team add`, `cadre app-store key add` and `cadre google-play account add` ask for it without showing it;
- for a Fly org only, the pipe in "Connect a Fly org" carries the token from `fly` to `cadre`.

A deploy token goes the other way: `cadre repo token` prints it, so the person runs it in a terminal outside this session, not with `!` or in the app's Terminal panel, and saves it where the call reads it. One seen in chat has leaked: they run `cadre repo token` again to replace it, and save the new one.

Ask the person only for names and IDs. You never see or carry a token, a key or a key file: when the person offers one in chat, leave it unused and send them to its command above, in their own terminal.

## A target's fields

In `cadre repo show <repo> --json`, each of the `targets` reads as its field names say, apart from these:

- `name` is unique across the repo's platforms;
- `status_url` sits next to `settings`, not inside it;
- `live` is `"live"`, `"not_live"`, `"not_checked"`, or `null` with nothing to check;
- `stores` is empty for any app but a mobile one, and a store's `public_build` is `null` until cadre saw one.

A mobile app's own `account` is `null` and its `tracked` is `false` until a build public on every store has its tag. That is expected: cadre reads the build's tag, so it knows the build's commit once the tag is pushed. From then on the app is tracked and its card lists the PRs each build holds; until then its merged PRs stay Merged.

A releases app's own `account` is `null` too: cadre reads its releases through the organization's code host connection.

A webhook app's own `account` is `null` too, and its `tracked` is `false` until its first report.

## When `cadre` refuses

Nothing is connected, or the wrong thing:

- `Fly isn't connected on <server> yet. Add an org with cadre fly org add <org>.`: no Fly org is connected. Ask the person which org runs the app, and offer to connect it as "Connect a Fly org" says.
- `Vercel isn't connected on <server> yet. Add a team with cadre vercel team add <team>.`: no Vercel team is connected. Ask the person which team runs the app, and send them to "Connect a Vercel team".
- `settings.app: isn't an app of a connected Fly org (…)`: no connected org lists the app; the parentheses name the connected orgs. Check the app's name with the person, or connect the org that runs it. When it goes on to say Fly refused the token of an org, or has no such org for its token, make a new token for that org and add it again, as "Connect a Fly org" says.
- `settings.project: isn't a project of a connected Vercel team (…)`: no connected team lists the project; the parentheses name the connected teams. Check the project ID with the person, or connect the team that owns it.
- `Fly refused this token for <org>.` or `Fly has no org <org> that this token can read.`: the token doesn't read that org. Check the org's name with the person, as `fly orgs list` shows it, and make the token for the right org.
- `Vercel refused this token for <team>.` or `Vercel has no team <team> that this token can read.`: the token doesn't read that team. Check the team's name with the person, and have them make a team-scoped token for the right team in the dashboard and add it again, as "Connect a Vercel team" says.
- `App Store: no connected key reads <id> (asked: <key-id>)` or `Google Play: …`: no connected key or account reads that app. The parentheses say what cadre asked. Check the Apple ID or the package name with the person, or have them connect the key or account that owns it, as "Connect a store's key" says.
- `platform: cadre can't read releases on <host> yet`: tell the person, and stop.
- `Cadre sends a key or a token over https only. Sign in to an https address first.`: this organization's login is on an address that isn't https, and nothing was sent. Tell the person: only they choose Cadre's address, and they sign in to an https one in their own terminal; then the person runs their add again in their own terminal, or you run the Fly pipe again.
- `No repo <repo> on <server>.`: cadre knows a repo once a project names it. Check the name with the person, or add the repo to a project as "Change a project" in [project.md](project.md) does.

An app's name:

- `name: is required`: a new Vercel app needs `--name <app>`. Ask the person for a short name for it.
- `name: isn't used on this platform`: a host cadre can't read takes no `--name`. Set it with `--platform <name>` alone.
- `name: must be lowercase letters, digits, - or _`: a name takes lowercase letters, digits, `-` or `_`, starts with a letter or digit, and runs to 63 characters. Pick one that fits with the person.
- `settings: <app> is already the <Platform> app of <other>, an app of <repo>. Set <other> instead, or unset it first.`: another app of the repo already points at that Fly app or Vercel project, and `cadre deploy --all` would deploy it twice. When the person meant to change `<other>`, set it with `--name <other>`; otherwise check the app with them.
- `name: <name> is already an app of <repo>: pick another name.`, `name: <name> was <other>'s name: pick another name.` and `name: <name> is the <Platform> app of <other>: pick another name.`: a set with `--name`, or a rename, to a name another app of the repo already answers to. Pick another name with the person.
- `name: <slug>/<n> would name <name> twice: drop one of its steps first.`: that milestone has a step for each of the two names. Drop one, as "Change a project" in [project.md](project.md) does, once the person agrees, then rename.
- `name: <app> is named after its platform and can't be renamed.`: an app on a host cadre can't read keeps its platform's name.
- `app: <app> is on <host>, which takes no token: set it with --platform webhook`, which the person's `cadre repo token` prints: connect it as "An app that reports its own deploys" says.
- `<repo> has no app <app>. Run cadre repo show <repo>.`: read the repo's apps and check the name with the person.

Removing:

- `<org> still reads <repos>. Unset or move those targets first.` or `<team> still reads <repos>. Unset or move those targets first.`: those repos' apps are read through that Fly org or Vercel team. Name them to the person; unset or move their targets only once they agree.
- `<key-id> still reads <repos>. Add the key that replaces it, set each of those apps again with cadre repo set, then remove this one.`: cadre refuses while an app uses the key or account. Do that in that order with the person, then remove it.
