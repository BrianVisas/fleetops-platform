# Workflow

I play two roles in this repo. Keep them separate.

## Customer

- Writes requirements as GitHub issues using the "Customer requirement" template.
- Every requirement has acceptance criteria that can be tested.
- Accepts a release by running the acceptance tests and filling in
  `docs/releases/<version>.md`.
- Reports problems with the "Bug report" template.

## Vendor (dev + ops)

1. Pick an issue from the board and move it to "In progress".
2. Create a branch: `feat/<issue-number>-short-name` or `fix/<issue-number>-short-name`.
3. Write code and tests together. Commit with Conventional Commits:
   - `feat: add vehicle registration endpoint`
   - `fix: reject telemetry with missing vehicle id`
   - `test:`, `ci:`, `docs:`, `refactor:`, `chore:`
4. Open a pull request, link the issue (`Closes #12`), fill in the template.
5. Merge only when CI is green, with the merge depending on the checks:

   ```sh
   sleep 20; gh pr checks --watch && gh pr merge --squash --delete-branch --body ""
   ```

   Run straight after `gh pr create`, `gh pr checks` finds no checks yet and
   returns at once, so a merge on the next line would go in untested (EL-036).
   The `sleep` gives GitHub time to register them, and `&&` stops the merge
   when they fail.
6. At the end of a phase, merge release-please's release pull request; it
   creates the tag and the GitHub release (ADR-0005). It is the one pull
   request merged without checks, because it has none: release-please pushes
   it with `GITHUB_TOKEN`, and GitHub starts no workflow for those pushes.
   Check that it changes only `CHANGELOG.md` and `.release-please-manifest.json`
   (`gh pr diff <number> --name-only`), then merge it without the wait. The
   gate is the run on `main` that the merge starts: the tag and the version's
   images come only after every check in it passed (ADR-0009).

## Rules

- No commits to `main` by hand. The one direct commit is CI's own
  `chore(dev): deploy sha-<commit>` after every merge (ADR-0011).
- A broken pipeline is fixed before new work starts.
- Non-obvious decisions get an ADR in `docs/adr/`.
- A change that moves configuration from one file to another, where Argo CD
  reads the two at different moments, is two pull requests: the first adds the
  new place and keeps the old one, the second removes the old one (EL-036).
- Cloud resources are created and destroyed with Terraform only.
