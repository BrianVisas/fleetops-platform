# ADR-0011: CI moves dev to each new image, by digest; promotion is a pull request

- Status: accepted
- Date: 2026-12-11

## Context

After package 4, Argo CD runs every environment from `deploy/gitops` on `main`
(ADR-0010), but a new image reached `dev` only when someone edited
`image.tag` in `envs/dev/values.yaml` by hand. `dev` still ran `sha-0123d6f`,
the image package 4 started with, while `main` moved on by ten merges.
Phase 4's goal is that merging to `main` ends with
the new version running in `dev`, that promotion to the next environment is a
pull request, and that a rollback is a revert.

Two more things were open:

- **What names the image.** A tag such as `sha-0123d6f` or `main` is a label
  the registry lets anyone with push access move. What ran on Tuesday and what
  runs after a reschedule on Wednesday can then differ with no change in git.
- **What protects `main`.** The GitHub API reported no branch protection and no
  rulesets on `main`. Anything with write access could force-push it or delete
  it, including history Argo CD deploys from.

## Options considered

How a new image gets into `dev`:

1. **CI writes it into git.** After `release.yml` has published the images, a
   job writes their digests into `dev`'s files and commits to `main`. Argo CD
   picks the commit up like any other.
2. **Argo CD Image Updater.** A controller in the cluster watches GHCR, and
   when a new image appears it writes the change back to git itself. It is the
   pull model Argo CD is built around, and it is what PHASE4.md planned to try
   next to option 1.
3. **Argo CD follows a moving tag** (`:main`, with `imagePullPolicy: Always`).
   Nothing is written to git, so git no longer says what runs, and a rollback
   is no longer a revert. Ruled out by Phase 4's goal.

Option 2 was ruled out on paper rather than built:

- To write back, Image Updater needs a git credential with **write** access
  inside the cluster. Today the cluster holds only read-only credentials (the
  deploy key and the `read:packages` token, ADR-0010), and a write key in the
  cluster is the larger risk.
- It is one more controller on a laptop that has no room to spare (EL-033).
- With option 1, the one workflow that builds, tests and publishes an image is
  also the one that deploys it, so one run shows the whole path.

How the image is named: by tag only, or by tag and digest. A digest
(`sha256:…`) is the hash of the image's content and cannot point anywhere
else. For a multi-architecture image it is the digest of the image index, the
list of the amd64 and arm64 images, so each node still pulls its own
architecture.

## Decision

- **dev follows main.** `release.yml` gets a `deploy to dev` job. Once every
  image of a commit on `main` is in GHCR, it runs
  `deploy/gitops/pin-images.sh dev sha-<commit>`, which asks the registry for
  each image's digest and writes `envs/dev/images/<service>.yaml`. It commits
  `chore(dev): deploy sha-<commit>` to `main` with `GITHUB_TOKEN`. GitHub starts
  no workflow for a push made with that token, so the commit cannot start CI
  again. Argo CD syncs `dev` within three minutes.
- **Images are pinned by digest.** Each environment has one file per service
  with `image.tag` and `image.digest`. The chart writes the image as
  `repository:tag@digest`: the digest decides what runs, the tag says which
  commit it was built from. `check-images.sh` fails CI when a file is missing,
  a digest is malformed, or an environment mixes images from several commits.
  The environments set `image.requireDigest`, so a service whose image file
  is not read fails to render instead of running the chart's default release
  (added after EL-036).
- **Promotion is a pull request.** `make promote FROM=dev TO=staging` copies
  `dev`'s image files to `staging` on a branch and opens a pull request listing
  each image and the commits it brings. Nothing is rebuilt or looked up again,
  so `staging` gets exactly what `dev` has been running. Merging it is the
  promotion; reverting it is the rollback.
- **main gets a ruleset** (`infra/github/ruleset-main.json`, applied with
  `make github-rulesets`): it cannot be deleted or force-pushed. It does not
  require pull requests, because `deploy to dev` commits directly.

## Consequences

- `main`'s history gets a `chore(dev): deploy` commit after every merge.
  `release-please-config.json` hides `chore` commits from the changelog.
- A rollback of `dev` by revert lasts until the next merge to `main`, which
  moves `dev` forward again. That is the intended behaviour for `dev`; an
  environment that must hold still is moved only by pull request, as
  `staging` is.
- The registry lookup uses the registry API with `curl`, not Docker, so it runs
  the same way in CI and on the Mac. On the Mac it uses the read-only token
  from `make gitops-bootstrap`.
- Merging without green checks is still possible: requiring pull requests and
  checks on `main` would also block the deploy commit, unless it ran as a
  GitHub App with its own token. That is an accepted risk for a one-person
  repository, and is revisited when the cloud environments arrive in Phase 6.
- This refines ADR-0010's environment layout: the image moved from
  `envs/<env>/values.yaml` into `envs/<env>/images/<service>.yaml`.
