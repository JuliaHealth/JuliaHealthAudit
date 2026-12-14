# Julia Ecosystem Audit

**Project**: Reproducible GitHub audit pipeline for Julia organizations
**Prepared by**: [@kosuri-indu](https://github.com/kosuri-indu)

## What This Is

A fully automated, reproducible audit of a **Julia GitHub organization**. It
checks every repository in the organization for documentation, CI and testing,
code coverage, package structure, registration and maturity, activity, issue
and PR handling, maintainers and contributors, then writes CSV files, charts,
a monthly history and a summary report.

**Use case**: find an ecosystem's strengths and gaps, guide community
contributions, and support grant-funded improvements.

The organization to audit is set in `audit_config.toml` (`target_org`). This
repository is set up for [JuliaHealth](https://github.com/JuliaHealth), whose
results feed the [JuliaHealth ecosystem health page](https://juliahealth.org/pages/ecosystem_health.html).
Changing that one value audits any other organization.

## Use It for Your Julia Organization

Any Julia community on GitHub (for example a domain organization like
JuliaHealth, JuliaImages or JuliaGeo) can run this audit on its own
repositories. Nothing in the code is specific to JuliaHealth.

### Does it fit your organization?

It works well when:

- your repositories live in **one GitHub organization**;
- your packages follow the usual Julia naming, with repository names ending in
  **`.jl`** (everything else is audited as a non-package: websites, tutorials, tools);
- your packages are registered in the **General** registry (unregistered
  packages are still audited; they're just reported as not registered).

See [What it doesn't do yet](#what-it-doesnt-do-yet) before you start.

### Set it up

1. **Fork this repository** into your organization (or your account).
2. **Turn on Actions in the fork.** GitHub doesn't run workflows in a fork until
   you enable them in the fork's **Actions** tab.
3. **Point it at your organization** in `audit_config.toml`:

   ```toml
   target_org = "YourOrg"
   include_private_repos = false
   ```

   Keep `include_private_repos = false` unless your fork is private: results
   are committed to the repository, so private repository names and stats would
   otherwise be published.
4. **Clear JuliaHealth's history.** Delete the files in `data/history/`. The
   history step refuses to mix two organizations' runs, so the first run stops
   with a message if you forget. The rest of `data/` and `RESULTS.md` are
   replaced by your first run.
5. **Create a token** and save it as a repository secret named `GH_TOKEN`
   (Settings → Secrets and variables → Actions → New repository secret).
   - Simplest and most complete: a **classic** personal access token with the
     `repo` and `read:org` scopes, created by someone with push access to your
     organization's repositories. This lets the audit verify who has write
     access (used for maintainers).
   - Any other token works too, but maintainers are then estimated from recent
     committers. See [Token access](#token-access).
6. **Optional: update your website after each run.** Set the repository
   variable `WEBSITE_DISPATCH_REPO` (Settings → Secrets and variables → Actions →
   Variables), for example `YourOrg/YourOrg.github.io`, and give `GH_TOKEN`
   write access to that repository. Your website then needs a workflow that
   listens for the `audit-data-updated` event and copies the data; JuliaHealth's
   [sync-audit-data.yml](https://github.com/JuliaHealth/juliahealth.github.io/blob/main/.github/workflows/sync-audit-data.yml)
   is a working example (change the repository it checks out to your fork).
7. **Run it.** Actions tab → "Ecosystem Audit" → "Run workflow". It then runs on
   its own on the 1st of every month.

### What you get

- `RESULTS.md`: a summary and all charts for your organization
- `data/results/audit_packages.csv`, `audit_non_packages.csv`,
  `audit_contributors.csv`: one row per repository or contributor
  (columns explained in [AUDIT_DIMENSIONS.md](AUDIT_DIMENSIONS.md))
- `data/results/lists/`: quick lists such as "which packages have no CI"
- `data/history/`: one row per monthly run, to track changes over time
- `data/visualizations/`: the chart images

### What it doesn't do yet

- **Several organizations in one run**: run one fork per organization.
- **Packages whose repository name doesn't end in `.jl`**, or **several
  packages in one repository** (a monorepo with `lib/PackageA`, `lib/PackageB`):
  these aren't detected as packages.
- **Registries other than General**: private or custom registries aren't checked.
- **Repositories hosted outside GitHub** (GitLab, Codeberg): not audited.
- **Very large organizations** (hundreds of repositories with thousands of
  issues each): the run works but can take hours, because it waits whenever the
  GitHub API limit (5,000 requests an hour) is reached.
- **Contributions other than commits** (reviews, issue triage) aren't counted.
- **Thresholds in a config file**: they're in code for now; see [Customize](#customize).

## Run the Audit

### GitHub Actions

The workflow runs on the 1st of every month and can be started by hand:

1. Go to the **Actions** tab in the GitHub repository
2. Select the **"Ecosystem Audit"** workflow
3. Click **"Run workflow"**
4. Select your branch (default: `main`)
5. Click **"Run workflow"**

The workflow will:
- Run the full audit pipeline
- Generate all charts and write `RESULTS.md`
- Append this run to the history files in `data/history/`
- Commit the results back to the branch it ran on
- Notify a website repository so it can rebuild with the new data (optional)

### Local Development

1. **Instantiate the Julia environment**:

   ```bash
   julia --project=. -e 'using Pkg; Pkg.instantiate()'
   ```

2. **Set the target organization** in `audit_config.toml`:

   ```toml
   target_org = "YourOrg"
   ```

3. **Add a GitHub token** in `.env` (or export `GITHUB_TOKEN` in your shell):

   ```
   GITHUB_TOKEN=github_pat_...
   ```

   Create one at [github.com/settings/tokens](https://github.com/settings/tokens).

4. **Run the audit**:

   ```bash
   julia --project=. scripts/main.jl
   ```

   History files in `data/history/` are only updated by the GitHub Actions run,
   so local runs don't add test rows to the history.

5. **Run the tests** (offline, no token needed):

   ```bash
   julia --project=. test/runtests.jl
   ```

### Token access

The token only reads data; the audit never writes to the audited repositories.

- **Public data** (repositories, files, issues, PRs, releases, contributors)
  works with any token.
- **Maintainers** are people with write access who committed recently. Reading
  who has write access needs a token with push access to the organization's
  repositories (for example, a token from an organization owner). Without it
  the audit still runs, but estimates maintainers from recent committers and
  marks them with `maintainers_source = committers` in the CSVs.
- If website notification is enabled, `GH_TOKEN` is also used to send the
  notification, so it needs write access to that website repository.
- Committing the results back to this repository uses the workflow's built-in
  `GITHUB_TOKEN` (the workflow grants it `contents: write`), not `GH_TOKEN`.

### Website notification

After a run that changed the results, the workflow can send a
`repository_dispatch` event (`audit-data-updated`) to a website repository so it
can copy the new data. It goes to:

- the repository named in the `WEBSITE_DISPATCH_REPO` variable, if set;
- otherwise `JuliaHealth/juliahealth.github.io`, but only when this repository
  is owned by JuliaHealth;
- otherwise nowhere (the step is skipped).

## What Gets Audited

Each repository in the target organization is checked across these categories:

- **Documentation & README**: `docs/` directory, Documenter.jl, `gh-pages` branch, README completeness, CONTRIBUTING, CODE_OF_CONDUCT
- **CI, Testing & Coverage**: CI that runs the tests, coverage uploads
- **Structure, Licensing & Maturity**: standard layout (`src/`, `test/`, `Project.toml`, ...), General registry status, maturity tiers, license presence and type
- **Activity, Releases & Engagement**: recent activity, releases, stars, downloads, contributors
- **Issues & PR Health**: open vs closed issues and PRs, time to merge
- **Contributors**: top contributors, contribution spread, engagement tiers

Repositories whose name ends in `.jl` are audited as packages; all others as
non-packages (websites, tutorials, tools).

- Exact definition of every column and rule: [AUDIT_DIMENSIONS.md](AUDIT_DIMENSIONS.md)
- How to read the charts: [CHARTS_GUIDE.md](CHARTS_GUIDE.md)
- Latest results: [RESULTS.md](RESULTS.md)

## Customize

The thresholds are in code for now, each in one place:

| What | Where | Current value |
| --- | --- | --- |
| "Active" maintainer window | `ACTIVE_MAINTAINER_MONTHS` in `scripts/utils.jl` | 6 months |
| "Abandoned" after no activity for | `ABANDONED_AFTER_DAYS` in `scripts/utils.jl` | 540 days (~18 months) |
| How far back to look for maintainers | `MAINTAINER_LOOKBACK_YEARS` in `scripts/utils.jl` | 10 years |
| Commits read per repository for maintainers | `MAX_COMMIT_PAGES` in `scripts/utils.jl` | 20 pages (2,000 commits) |
| Maturity tiers (Mature / Stable / Early Release) | `classify_package_maturity` in `scripts/utils.jl` | 20+ / 5–19 / 1–4 registered versions |
| Contributor tiers (Core / Regular / Occasional / One-time) | `classify_contributor_tier` in `scripts/utils.jl` | see [contributor tiers](AUDIT_DIMENSIONS.md#contributor-tiers) |
| Known bot accounts | `KNOWN_BOT_LOGINS` in `scripts/utils.jl` | list in the file |

If you change a rule, update [AUDIT_DIMENSIONS.md](AUDIT_DIMENSIONS.md) to
match, and run the tests.

## Troubleshooting

**The run is slow or waits on "GitHub rate limit hit".** A token allows 5,000
API requests an hour. Large organizations can use more than that; the audit
then waits for the limit to reset and carries on by itself.

**"Token cannot read collaborator permissions" warning.** The token doesn't
have push access, so maintainers are estimated from committers. See
[Token access](#token-access).

**A package I expected to be registered shows as not registered.** Check
`data/results/registry_mismatches.csv`. `different_repository` means the
registry entry for that name belongs to another repository (or this repository
is a fork of the registered one). See
[registry files](AUDIT_DIMENSIONS.md#registry-files-02_discover_registryjl).

**"Failed to audit ..." in the log.** That repository couldn't be read even
after retries, and is left out of the CSVs rather than recorded with zeros. The
end of each step lists which repositories were left out.

**"... holds history for X, but this run audits Y".** The history files belong
to another organization (usually JuliaHealth's, left over in a fork). Delete
the files in `data/history/` and run again.

**No new rows in `data/history/` after a local run.** Expected: history is only
written by the GitHub Actions run.

**Downloads are blank for some packages.** juliapkgstats.com couldn't be reached
during that run. Unregistered packages show 0.

## Repository Layout

```
scripts/
  ├── main.jl                     runs every step in order
  ├── config.jl                   reads audit_config.toml
  ├── utils.jl                    GitHub API client and shared rules
  ├── audit/
  │   ├── 01_separate_packages.jl
  │   ├── 02_discover_registry.jl
  │   ├── 03_audit_packages.jl
  │   ├── 04_audit_non_packages.jl
  │   ├── 05_audit_contributors.jl
  │   └── generate_audit_lists.jl
  ├── visualizations/
  │   ├── viz_packages.jl
  │   ├── viz_nonpackages.jl
  │   ├── viz_contributors.jl
  │   └── visualize.jl
  ├── history/
  │   └── 01_update_temporal_csvs.jl
  └── report/
      └── generate_results.jl     writes RESULTS.md

test/
  └── runtests.jl

templates/                        package templates and guides

data/
  ├── results/
  │   ├── lists/
  │   │   └── *.csv
  │   ├── packages.csv
  │   ├── non_packages.csv
  │   ├── registry_packages.csv
  │   ├── registry_mismatches.csv
  │   ├── audit_packages.csv
  │   ├── audit_non_packages.csv
  │   └── audit_contributors.csv
  ├── history/
  │   ├── run_summary.csv
  │   └── monthly_tops.csv
  └── visualizations/
      └── *.png
```

## Package Templates

[templates/](templates/) has files and guides for Julia packages: a package
skeleton (README, CONTRIBUTING, Code of Conduct, formatter config), CI
workflows, and guides for documentation, layout, maintenance and registration.
They cover the same standards the audit checks.

## A Note on the Repository Name

This repository is still called `JuliaHealthAudit` because the JuliaHealth
website copies its data from `JuliaHealth/JuliaHealthAudit` (in that site's
`.github/workflows/sync-audit-data.yml`). If the repository is renamed, update
that workflow in the same change. GitHub redirects renamed repositories, but
relying on the redirect isn't worth the risk.

## Acknowledgments

This project was developed with assistance from GitHub Copilot where helpful. All code has been carefully reviewed, tested and validated before integration into the pipeline.
