# Maintainers

How the GitHub repository is set up and why. The settings live on GitHub, not in the repo, so this page is the record of what they should be. If GitHub and this page disagree, one of them is wrong: find out which and fix it. Contributors only need [CONTRIBUTING.md](../CONTRIBUTING.md).

## Who can do what

- **Admin** (`orue`): the only person who changes settings, rules and collaborators.
- **Write** (`mrreband`): opens branches, reviews and approves PRs. Can't change settings or rules.
- Both are code owners ([`.github/CODEOWNERS`](../.github/CODEOWNERS)). The ruleset below has one exception: the admin role may bypass it **on a pull request only**, so the admin can merge their own PR without a second approval. Nobody can push straight to `main`, the admin included. `mrreband` has no bypass and needs an approval for every merge.
- The bypass is a convenience for the main developer, not a replacement for review. Ask the other maintainer to review changes to `scripts/`, `quadlets/`, `compose/`, `configs/` and `.github/`, and look at the checks before merging: a bypass also skips failing required checks. Each bypass is recorded on the PR and in the audit log.
- Both accounts need two-factor authentication, ideally a passkey or hardware key. The rules protect nothing if an account is taken over. GitHub can't show this to us, so check it now and then.
- Add a maintainer only after you trust them with `sudo` on every server that runs the lab: what they approve gets pulled and run there.

## The ruleset on `main`

[`.github/rulesets/protect-main.json`](../.github/rulesets/protect-main.json) is an export of the ruleset `protect-main`. GitHub doesn't read the file; it's the record. To restore the rules, import it under **Settings → Rules → Rulesets → New ruleset → Import a ruleset**.

| Rule | Why |
|---|---|
| Pull request, 1 approval from a code owner | A second person reads every change. The author can't approve their own PR. The admin can bypass this on a PR (see above). |
| New commits dismiss approvals; the last push must be approved | Nothing changes after it was approved. |
| Conversations must be resolved | Review comments aren't skipped. |
| Required checks: ShellCheck, Unit tests, Example tests, Quadlet files, Spelling (cspell), Compose files | Names must match the jobs in `.github/workflows/lint.yml`. |
| Branch up to date before merging | The checks ran on what will actually be on `main`. |
| Squash merge only, linear history | One reviewed commit per change. |
| Signed commits | Applies to what lands on `main`. GitHub signs a squash merge made in its web UI, so contributors don't need to sign their own commits. |
| No deletion, no force-push | History can't be rewritten. |

**Renaming or adding a CI job** means changing the required checks in the ruleset in the same sitting, or merging blocks on a check that never runs (or the new check isn't required). Update the JSON export too.

**If the other maintainer is away,** the admin merges their own PRs with the bypass above. If a change to the ruleset itself is needed, or a non-admin's PR has to merge, the admin can set the ruleset to disabled, merge, and set it back to active. Settings changes show up in the audit log. Say why in the PR.

## Other settings

- **Merging:** squash only; branches deleted after merge; wiki and projects off.
- **Actions:** only GitHub-owned actions, pinned to a commit SHA. The default token is read-only and Actions can't approve PRs. Never use `pull_request_target`, and never give a workflow secrets that a fork's PR can reach.
- **Dependabot:** alerts and security updates on; `.github/dependabot.yml` proposes updates to the actions. Read each one: a bump runs new code in CI.
- **Open gap:** the ShellCheck download in `lint.yml` isn't checked against a checksum.

## Settings that need a public repository

These aren't available while the repo is private. Turn them on right after it goes public.

- **Settings → Code security:** secret scanning, push protection, private vulnerability reporting (`SECURITY.md` links to it).
- **Settings → Actions → General:** require approval for workflows from all outside contributors.
- Check that Dependabot alerts are on, and consider CodeQL.

## Before making the repo public

1. Every open PR that is needed for green checks on `main` is merged, and `main` is green.
2. A history scan finds no secrets: `git log -p --all --no-color | gitleaks stdin --redact`. Anything found is rotated, because removing it from the history doesn't unpublish it.
3. Look at what the history and files say about you and your servers: commit emails, hostnames, IP addresses, names.
4. Both maintainers have two-factor authentication.
5. Make the repo public, then do the list above, then check **Settings → Rules** still shows `protect-main` as active.
