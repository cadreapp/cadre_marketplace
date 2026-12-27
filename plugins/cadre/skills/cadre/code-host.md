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
2. Take `<host>`, the host name without user or port, from the pull request's address, or from the origin's before there is one.
3. Run the check, which a missing `gh` fails too: `gh auth status --active --hostname <host>`.
   - On `unknown flag: --active`, run it without `--active`.
   - When it fails on the host of an ssh origin, which can be an alias such as `github-work`, `<host>` becomes the `hostname` that `ssh -G <host>` prints, or `github.com` when that is `ssh.github.com`. When this changes `<host>`, run the check once more.
4. When the check succeeds, use `gh`:
   - to open, on the pull request's branch: `gh pr create --base <default> --title <title> --body-file <file>`; in a checkout on no branch, as a release's worktree, add `--head <branch>`; on a fork, add `--repo <full_name>`;
   - to edit: write `gh pr view <pr-url> --json body -q .body` to a temporary file, make only that change there, then run `gh pr edit <pr-url> --body-file <file>`.

   When `gh` refuses, go on to step 5.
5. Otherwise the person makes the change. Tell them why it is theirs, by the first of these that fits:
   - `gh` refused in step 4: the line it printed;
   - `<host>` is `github.com`: `gh` is missing or not signed in, and once it is installed, `gh auth login` lets you do it next time;
   - any other host: you have no tool signed in to `<host>`.

   Then give them all it takes, word for word, and stop until they say it is done:
   - to open: the branch, the `<default>` it merges into, the title and the whole description. Ask for the new pull request's address;
   - to edit: the pull request's address and the exact change, the line to add or the item to tick, named as the person or `cadre deploy` named it.
