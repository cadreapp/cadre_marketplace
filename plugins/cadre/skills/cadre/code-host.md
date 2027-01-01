# The code host

## Which repo

1. Read the origin's address. This prints it without its `.git`, and without the user name or token an https address can hold:

   ```bash
   git remote get-url origin | sed -E 's#^([a-z+]+://)[^/]*@#\1#; s#/+$##; s#\.git$##'
   ```

   With no origin, tell the person, and ask which repo the checkout is.
2. Read the `full_name` of each repo in question, a milestone's repos or the one a prompt names: `cadre repo show <repo> --json`. On `No repo <repo> on <server>.`, Cadre doesn't know that repo yet and it has no `full_name`: go on with the others.
3. Take the first case that fits, whatever the case of the letters:
   - The address ends with a repo's `full_name`, right after a `/` or a `:`: the checkout is that repo.
   - Only the address's last part matches, a repo's name or the last part of a repo's `full_name`, as after a move or on a fork: ask the person whether the checkout is that repo. On no, take the next case.
   - None: the checkout is another repo. Tell the person so, with the address: a repo renamed on its code host shows there.

With no repo to compare with, as when a project's `repos` are written, the name is the last part of the address, in lowercase.

## The default branch

`git ls-remote --symref origin HEAD` prints it, `<default>`, on its `ref:` line, after `refs/heads/`. With no such line, ask the person.

## Changing a pull request

1. To open one, push its branch to the origin when the origin lacks its last commit. When the origin refuses, tell the person what it printed, and stop.

   On a fork, the pull request merges into the main repo's default branch: in the steps below, `<default>` is the one this command prints, run in the checkout, read as "The default branch" says. It asks the origin's address with the fork's `<path>`, such as `ana/web/api`, replaced by the main repo's `<full_name>`, and cuts from what it prints any token that address holds:

   ```bash
   git ls-remote --symref "$(git remote get-url origin | sed 's#<path>#<full_name>#')" HEAD 2>&1 | sed -E 's#(://)[^/]*@#\1#'
   ```
2. Take `<host>`, the host name without user or port, from the pull request's address or, before there is one, from the origin's, printed as step 1 of "Which repo" prints it.
3. Run these checks in order until one succeeds; a missing tool fails its check too:
   - `gh auth status --active --hostname <host>`. On `unknown flag: --active`, run it without `--active`;
   - `glab auth status --hostname <glab-host>`, `<glab-host>` being `<host>`, or `<host>:<port>` when the address starts with `http` and holds a port.

   When both fail and `<host>` was taken from an ssh origin's address, it can be an alias such as `github-work`: `<host>` becomes the `hostname` that `ssh -G <host>` prints, or `github.com` when that is `ssh.github.com`, or `gitlab.com` when that is `altssh.gitlab.com`. When this changes `<host>`, run the checks once more.
4. Use the tool whose check succeeds. Run each of its commands on its own. When one fails, the read of an edit included, go straight to step 5. To edit, with the change made, read the description once more right before the update: when it differs from the first read, make the change on the second read instead.

   With `gh`:
   - to open, on the pull request's branch: `gh pr create --base <default> --title <title> --body-file <file>`; in a checkout on no branch, as a release's worktree, add `--head <branch>`; on a fork, add `--repo <full_name>`;
   - to edit: write `gh pr view <pr-url> --json body -q .body` to a temporary file, make only that change there, then run `gh pr edit <pr-url> --body-file <file>`.

   With `glab`, which takes a repo named without its host for one on gitlab.com, so `--repo` always holds the full address:
   - to open, from a new temporary folder, since `glab` fails in a checkout whose origin's host it doesn't know: `glab mr create --yes --repo https://<glab-host>/<path> --source-branch <branch> --target-branch <default> --title <title> --description-file <file>`. `<path>` is the repo's whole path in the origin's address, such as `acme/web/api`, and `<file>` a full path. On a fork, `--repo` takes `https://<glab-host>/<full_name>`, and add `--head <path>`;
   - to edit: write `glab mr view <pr-url> --repo <repo-url> --output json --jq .description` to a temporary file, make only that change there, then run `glab mr update <pr-url> --repo <repo-url> --description-file <file>`. `<repo-url>` is the part of `<pr-url>` before `/-/`.
5. Otherwise the person makes the change. Tell them why it is theirs, by the first of these that fits:
   - a command failed in step 4: the error it printed;
   - `<host>` is `github.com`: `gh` is missing or not signed in, and once it is installed, `gh auth login` lets you do it next time;
   - `<host>` is `gitlab.com`, or the pull request's address holds `/-/merge_requests/`: `glab` is missing or not signed in, and once it is installed, `glab auth login --hostname <glab-host>` lets you do it next time;
   - any other host: you have no tool signed in to `<host>`.

   Then give them all it takes, word for word, and stop until they say it is done:
   - to open: the branch, the `<default>` it merges into, the title and the whole description. Ask for the new pull request's address;
   - to edit: the pull request's address and the exact change, the line to add or the item to tick, named as the person or `cadre deploy` named it.
6. When the change opened a pull request from a fork with a `Cadre:` line, or added or changed that line on one, by you or by the person, link it to the milestone and the app the line now names, as "Link a pull request by hand" in [milestone.md](milestone.md) says: Cadre follows the line only on a pull request from a branch of the repo itself.
