# Subsflow

A personal iPhone and Mac app (Swift, SwiftUI) that finds Subscriptions in Gmail Receipts and keeps them in
one list. There is no server of our own.

## Read before you work

- [GLOSSARY.md](GLOSSARY.md): before naming anything in code, messages or documents. Use its terms and
  avoid the words it lists under _Avoid_.
- [docs/PLAN.md](docs/PLAN.md): before starting a feature or changing behaviour. It says how the app should
  behave, look and be built. What to build now is in the GitHub issues.
- [docs/adr/](docs/adr/): before touching the Gmail connections, how Receipts are read, or storage.

**This repository is public.** Receipts, email addresses and other personal data never go into code, tests,
fixtures, logs, issues or pull requests. Use made-up examples.

Write code, documents, commits, issues and pull requests in English, whatever language the chat is in.

## Variables and secrets

All configuration for builds and CI is stored in GitHub, never committed to the repository.

- **Not sensitive** (such as a team id or bundle id): GitHub Actions variables, read as `${{ vars.NAME }}`.
- **Sensitive** (such as API keys, passwords, certificates and tokens): GitHub Actions secrets, read as
  `${{ secrets.NAME }}`. Never put these in variables, which are shown in plain text in logs.
- When a change needs a new variable or secret, name it in the pull request and say what it is for, without
  its value.
- For local work, keep values in the Keychain or an ignored file.

The owner's own app passwords and API keys, entered in the app, are not configuration. They live only in the
Keychain, as [docs/PLAN.md](docs/PLAN.md) describes.

## GitFlow

Nothing is committed or pushed directly to `master`. Every change, documents included, starts on its own
branch. `master` and `develop` change only through pull requests, with green CI once CI exists.

| Branch | Starts from | Pull request into |
|---|---|---|
| `feat/…`, `fix/…`, `docs/…`, `chore/…` | `develop` | `develop` |
| release: `develop` itself | | `master`, then tag `vX.Y.Z` |
| `hotfix/…` | `master` | `master`, then `master` → `develop` |

1. Before the first edit, check the current branch. On `develop` or `master`, start a new one:
   `git fetch origin && git switch --no-track -c feat/24-short-name origin/develop`
   (`origin/master` for a hotfix).
2. Put the issue number in the name when there is an issue, and `Closes #<issue>` in the pull request.
3. Start commit messages with the type: `feat: …`, `fix: …`, `docs: …`, `chore: …`.
4. Bring a branch up to date by merging its base into it. Pushed history stays as it is: correct it with a
   new commit. Pull requests are merged with a merge commit.
5. Merge your own pull request into `develop` once CI is green. If CI fails, fix it.
6. Merge into `master` (a release or hotfix) only with the user's approval. Tell them what you want to release
   and wait for their answer. If they already told you to release it, that is the approval.
