---
title: Upgrading GitLab
---

The OneCommons (`oc`) fork of GitLab is based on GitLab FOSS 19.7. This page explains how the fork is laid out against upstream, how branches work, how upstream changes come in, and how releases are tagged and built.

## Repositories

| Repository | Purpose |
|------------|---------|
| `github.com/onecommons/gitlab-oc` | This repository, the GitLab 19.7 fork. The `upstream` remote is `https://gitlab.com/gitlab-org/gitlab-foss.git`. |
| `gitlab.com/onecommons/gitlab-foss` | The GitLab-side mirror (remote `mirror`). Release tags are pushed here, and Cloud Native GitLab (CNG) builds the images from it. It shares history with `gitlab-oc`. |
| `gitlab.com/onecommons/CNG` | Our fork of CNG, the GitLab image build. |
| `github.com/onecommons/unfurl-gui` | Most of the frontend, consumed as the `oc-pages` package pinned in `yarn.lock`. |

The repository is public and has no `ee/` or `jh/` directory. It must never contain GitLab EE code. Fork code lives under `oc/`.

The earlier 15.11 line lives in `github.com/onecommons/gitlab-uc`, which is based on GitLab EE. It generates a patch and applies it to `gitlab-foss` with `on-oc.sh` and `on-foss.sh`. That process is described in that repository's `doc/oc/deploying.md` and does not apply here.

## Our fork's relationship with upstream

`main` is upstream's tag `v19.3.0-rc42` (commit `ef0ff4b5d63`, 2026-08-18), the first 19.3 tag on upstream's `19-3-stable` branch, plus the fork's commits, plus the merges of later upstream tags. The `VERSION` file names the newest one merged.

The tag `v19.3-base` in our repository marks the upstream commit the 19.3 line started from, `v19.3.0-rc42`, and `v19.7-base` marks `v19.7.0-rc42`, where the 19.7 line starts. Each version's starting point gets a tag named the same way.

The fork takes upstream versions by merging them, never by rebasing. Rebasing replaces every fork commit at each upgrade. Release tags, the commits other repositories pin, and CI history would then point at commits that no longer exist on the branch, and every checkout would have to reset. A merge keeps the commits and resolves conflicts once, in the merge commit.

Every fork commit subject starts with `oc:` and follows Conventional Commits: `oc: <type>(<scope>): <Description>`. To list exactly the fork's changes:

```shell
git log --oneline --first-parent --no-merges v19.3-base..main
```

Most fork code is under `oc/` and attaches to upstream classes with prepended `OC::` modules (`prepend_mod_with`). When an in-place edit to an upstream file is unavoidable, it is marked with an `# OC Change` comment (`-# OC Change` in HAML). To find every divergence from upstream, search for the marker:

```shell
git grep -n "OC Change"
```

## Updating main with the latest in oc-patches

`main` is the default branch and only gets commits that passed CI. Releases are tagged from `main`.

Work lands on `oc-patches`. To promote it:

1. Push `oc-patches`.
1. Start the spec workflow on it:

   ```shell
   gh workflow run spec.yml --ref oc-patches
   ```

1. When the workflow passes, fast-forward `main` to `oc-patches` and push `main`.

CI is GitHub Actions, in `.github/workflows/`. `ci.yml` runs on every push. `spec.yml` runs on pushes to `main`, on pull requests, nightly on `main`, and by hand. The nightly run adds a slow `heavy` stage. It skips itself when neither `main` nor the GDK image changed since the last passing nightly. The CI section of [`.ai/oc.md`](https://github.com/onecommons/gitlab-oc/blob/main/.ai/oc.md#ci) has the details.

## Merge an upstream patch release

Upstream's patch releases, the fixes on upstream `19-3-stable`, are merged into `oc-patches` as upstream publishes them. On `oc-patches`:

```shell
git fetch upstream tag v19.3.8 --no-tags
git merge v19.3.8
bundle install
```

Run `bundle install` because patch releases can change `Gemfile.lock`. If a patch release changes `yarn.lock`, regenerate it as described in the next section instead of keeping the merged text. Then run the spec workflow and promote to `main` as usual.

## Upgrade to a new upstream version

Upstream's first tag for each minor version is `vX.Y.0-rc42`. GitLab starts release-candidate numbering at 42, then continues with rc43, rc44 and `vX.Y.0`. In `gitlab-foss`, each stable branch continues from the previous one: `v19.2.0` is an ancestor of `v19.3.0-rc42`, and `v19.3.0-rc42` is an ancestor of `v19.4.0-rc42`. The next version's first tag therefore merges directly into a branch that already holds the 19.3.x patches.

Upstream's `master` is no substitute for a version that isn't tagged yet. In `gitlab-foss`, `master` and the stable branches have shared no history since GitLab 12.10, so a merge of `master` conflicts in almost every file. Wait for the `rc42` tag.

An upgrade to a new GitLab version has to redo the following:

- **`yarn.lock`**: Regenerate it instead of merging it. Take upstream's `yarn.lock` and run `yarn install`, which adds oc-pages and its dependencies. The fork vendors upstream's Yarn release under `.yarn/releases/` and points `yarnPath` in `.yarnrc.yml` at it: replace it when upstream's `packageManager` names a new one. Then re-pin `oc-pages` to the head of the `unfurl-gui` branch named in `package.json`. The script commits the change:

  ```shell
  oc/scripts/update-oc-pages.sh
  ```

- **`# OC Change` markers**: Review every marker against the new upstream code.
- **Overrides**: The `static` stage of the spec workflow runs `rake lint:static_verification`. It catches an `override` whose upstream method is gone, which is usually the first thing an upgrade breaks. The `upstream` stage runs the upstream specs that cover files the fork edits.
- **CNG**: Create an `oc-X-Y` branch from upstream CNG's matching tag plus our CNG commits. `cng-release.yml` builds each release on the branch for the minor version in its `VERSION` file. CNG's `master` targets newer GitLab and breaks components such as kas on older versions, so each GitLab minor version needs its own branch. The 19.7 branch is `oc-19-7`, which is upstream CNG's `v19.7.0` tag plus our commits. Releases from 19.3 run their own copy of the workflow, which uses the branch the `CNG_REF` repository variable names, `oc-19-3`. Delete the variable once 19.3 is no longer released.
- **GDK CI image**: Rebuild it with `gh workflow run gdk-image.yml`. It also rebuilds weekly on Sundays from the default branch. Use `-f ref=` to pick another fork ref. To test an upgrade branch before it reaches `main`, build it under its own tag, `gh workflow run gdk-image.yml --ref <branch> -f tag=X.Y`, and run the specs on it with `gh workflow run spec.yml --ref <branch> -f gdk_image=ghcr.io/onecommons/gitlab-oc/gdk:X.Y`.
- **`.ai/oc.md`**: Update it. It describes the specifics of the current version.

## Planned: stable branches

> [!note]
> This section describes a plan. None of it is set up yet.

Only one GitLab version is in use, so there is no stable branch yet: patch releases merge into `oc-patches`. A stable branch is created only when work on the next minor version begins. For 19.4:

1. Tag upstream `v19.4.0-rc42` as `v19.4-base`.
1. Create `19-3-stable-oc` from `main`. Production stays on it, and later 19.3.x patch releases merge into it. Releases from it use:

   ```shell
   RELEASE_BRANCH=19-3-stable-oc sh oc/scripts/release.sh --no-latest
   ```

1. On `oc-patches`, merge `v19.4-base`, resolve the conflicts, and work through the upgrade checklist. Then promote to `main` as usual.
1. Merge 19.4.x patch releases into `oc-patches` until 19.5 work begins, and repeat the cycle.

### Skipping minor versions

The fork doesn't have to release every minor version. Merging a later minor's `rc42` tag works the same way, because each stable branch continues from the previous one.

Production's database still has to pass through upstream's required upgrade stops, listed in `config/upgrade_path.yml`. For 19.x they are 19.2, 19.5, 19.8 and 19.11. To skip a stop in the fork, run upstream's own CE images for the stop's newest patch release against the database, keep the site closed until its batched background migrations finish, and then deploy the fork's release. Before that:

- Deploy a fork release that has no migration version in common with the stop's tag.
- Check that no upstream migration in the range rewrites a table the `oc_*` foreign keys reference.
- Let the fork's Sidekiq queues drain.

Both checks are under "Migrations and new tables" in [`.ai/oc.md`](https://github.com/onecommons/gitlab-oc/blob/main/.ai/oc.md#migrations-and-new-tables). The upgrade from 19.3 to 19.7 is the first to work this way.

## Maintenance mode

Maintenance mode makes the instance read-only. Pages, clones and fetches keep working, and users can still sign in, but these are refused:

- Web, REST and GraphQL writes.
- Pushes over HTTPS and SSH.
- The GitLab Shell `personal_access_token` and `2fa_recovery_codes` commands.

Every page shows a read-only banner, and SSO sign-in creates no new accounts. Migrations and batched background migrations still run. A few Sidekiq jobs, such as Git garbage collection, skip their work.

It is the `maintenance_mode` application setting, which only EE shows in the **Admin** area. Set it from the toolbox pod, and set it to `false` to end it:

```shell
gitlab-rails runner 'ApplicationSetting.current.update!(maintenance_mode: true)'
```

Running pods notice within a minute (`application_settings_cache_seconds`). The setting is stored in the database, so pods that start later are read-only from their first request, in any fork release since `19.3.10-26-12-11a`. Upstream's own images ignore it.

### Keeping the site up during an upgrade

> [!note]
> This procedure has not been rehearsed yet.

To leave the site up for browsing during an upgrade, instead of closing it:

1. Turn maintenance mode on while the old release is running.
1. Deploy the new release. The old pods serve read-only until the new ones are ready, and the new ones start read-only.
1. Check the new release, then turn maintenance mode off.

Upstream's images for a [required stop](#skipping-minor-versions) ignore the setting, so close the site while they run. After the stop, the old release can be deployed again, still read-only, until the new one is ready. Upstream doesn't support old code on a newer schema, so check its pages on staging first, and run neither its Sidekiq nor its migrations job.

Two safeguards:

- `PGOPTIONS=-c default_transaction_read_only=on` in the old release's webservice and toolbox `extraEnv` makes PostgreSQL refuse their writes too, from the first connection. It needs a direct connection, because PgBouncer rejects the option. Turn maintenance mode off from a toolbox that doesn't have it.
- The chart's upgrade check compares the new chart with the previous deploy. Chart 10.7.0 requires chart 10.5 and GitLab 19.5. If an older chart was deployed in between, set `upgradeCheck.enabled: false` for the next deploy.

## Releases

Run the release script from the repository root:

```shell
sh oc/scripts/release.sh [--dry-run] [--force] [--no-latest] [<tag>] [commit]
```

The commit defaults to `HEAD`.

### Tag names

Tags look like `<VERSION>-<YY-MM-DD><letter>`, for example `19.3.7-26-12-01a`. `VERSION` comes from the commit's `VERSION` file, and the letter counts the releases made that day. Without a tag argument, the script picks the next free tag for today.

The tag is what the instance's `/help` page shows as the current version.

### Before you tag

1. Run the production frontend build locally:

   ```shell
   CI=true RAILS_ENV=production NODE_ENV=production yarn build
   ```

   Keep the symlinks under `oc/app/assets/javascripts` as committed, not pointed at a local `unfurl-gui` checkout. Production assets build with Rspack, because the webpack config lacks the oc-pages rules.

1. Check that `onecommons/CNG` has no branch pipeline pending. Pushing a branch to `onecommons/CNG` starts one, and the release's runners pick up its jobs. Cancel it first.

The commit must already be on GitHub's `main`. `--force` releases a commit that isn't. The branch checked is `main`, unless the `RELEASE_BRANCH` environment variable names another.

### What the script does

The script creates an annotated tag and pushes it to the mirror first, then to GitHub. The mirror goes first because the GitHub workflow checks that the mirror has the tag before it starts anything.

The tag push to GitHub starts `.github/workflows/cng-release.yml`. The workflow triggers a pipeline on the `onecommons/CNG` branch for the release's version, such as `oc-19-7` for 19.7.0, and hosts runner jobs for it. The images are tagged with the release tag, and also with `latest` unless you used `--no-latest`.

`--no-latest` is recorded as `Latest: false` in the tag message. Use it for a release that isn't the newest, such as a backport.

To rerun the workflow by hand for an existing tag, run the tag's own copy of it. Without `--ref`, `main`'s copy runs, which may belong to another version:

```shell
gh workflow run cng-release.yml --ref <tag> -f tag=<tag>
```

Add `-f latest=true` or `-f latest=false` to override the tag's setting. By default the workflow follows the tag.
