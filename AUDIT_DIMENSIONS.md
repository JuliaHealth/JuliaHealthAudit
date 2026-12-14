# Audit Dimensions

Every column the audit writes, and how it is worked out. Columns are listed in
the order they appear in each CSV.

Only **public** repositories of the target organization are audited, unless
`include_private_repos = true` is set in `audit_config.toml`.

## Packages Audit (`03_audit_packages.jl`)

**Target:** repositories in the target organization whose name ends in `.jl`
**Output:** `data/results/audit_packages.csv`

| Metric Name               | Type    | Description |
| ------------------------- | ------- | ----------- |
| package_name              | String  | Repository name (includes `.jl`) |
| github_repo_url           | String  | Full GitHub repository URL |
| in_general_registry       | Boolean | Registered in the General registry **from this repository** (a same-named package from another repo doesn't count) |
| registry_versions_count   | Integer | Number of versions registered in General (from `Versions.toml`) |
| package_maturity          | String  | Mature / Stable / Early Release / Registered (No Releases) / Not Registered (see below) |
| is_fork                   | Boolean | Repository is a fork |
| is_archived               | Boolean | Repository is archived |
| has_src_dir               | Boolean | `src/` directory exists |
| has_test_dir              | Boolean | `test/` directory exists |
| has_project_toml          | Boolean | `Project.toml` exists |
| has_license               | Boolean | License file in the repo root (`LICENSE*`, `LICENCE*`, `COPYING*`) or a license detected by GitHub |
| follows_standard_layout   | Boolean | All of: src, Project.toml, license, test, docs, test CI, Documenter, coverage |
| has_docs_dir              | Boolean | `docs/` directory exists |
| has_gh_pages              | Boolean | `gh-pages` branch exists |
| uses_documenter           | Boolean | `docs/make.jl` exists |
| has_contributing_md       | Boolean | CONTRIBUTING file in `.github/`, the root or `docs/`, or a default in the org's `.github` repository (same places GitHub looks) |
| has_code_of_conduct       | Boolean | CODE_OF_CONDUCT file, same places as above |
| has_ci_workflow           | Boolean | CI runs the tests: a GitHub Actions workflow using `julia-actions/julia-runtest`, `Pkg.test` or `runtests.jl`, or a Buildkite pipeline. TagBot/CompatHelper-only workflows don't count |
| has_github_actions        | Boolean | Any GitHub Actions workflow file exists |
| has_code_coverage         | Boolean | Coverage is uploaded: a Codecov/Coveralls/Codacy config file, or a workflow that uploads to one of them |
| releases_count            | Integer | Number of published GitHub releases |
| latest_release_date       | Date    | Date of the latest GitHub release |
| pushed_at                 | Date    | Last push to any branch |
| stars                     | Integer | GitHub stars |
| monthly_downloads         | Integer | Monthly downloads from juliapkgstats.com (0 if not registered, blank if the service couldn't be reached) |
| total_downloads           | Integer | Total downloads from juliapkgstats.com (same rules) |
| open_issues_count         | Integer | Open issues (excluding PRs) |
| closed_issues_count       | Integer | Closed issues (excluding PRs) |
| issue_resolution_rate     | Float   | % of issues closed; blank if the repo has no issues |
| open_prs_count            | Integer | Open pull requests |
| closed_prs_count          | Integer | Closed or merged pull requests |
| pr_resolution_rate        | Float   | % of PRs closed or merged; blank if the repo has no PRs |
| readme_has_code_blocks    | Boolean | README has at least one fenced code block |
| readme_line_count         | Integer | Lines in the README |
| readme_has_install        | Boolean | README has an install / getting started / setup heading |
| readme_has_usage          | Boolean | README has a usage / examples / quick start / tutorial heading |
| readme_has_contributing   | Boolean | README has a contributing heading or links CONTRIBUTING.md |
| readme_lists_count        | Integer | List items |
| readme_links_count        | Integer | External links |
| readme_code_blocks_count  | Integer | Fenced code blocks |
| readme_badges_count       | Integer | Badges |
| readme_sections_count     | Integer | `##` section headings |
| readme_completeness_score | Integer | 0–8, one point each for: install, usage, contributing, ≥3 list items, ≥5 links, ≥2 code blocks, ≥1 badge, ≥4 sections |
| style_guide_type          | String  | `style` from `.JuliaFormatter.toml` (`default` if unset), `runic` if CI runs Runic.jl, else `none` |
| license_type              | String  | License SPDX id from GitHub (e.g. MIT), `Unknown` if none detected |
| human_contributors_list   | String  | Semicolon-separated human contributors (by commits) |
| human_contributors_count  | Integer | Number of human contributors |
| bot_contributors_list     | String  | Semicolon-separated bot contributors |
| bot_contributors_count    | Integer | Number of bot contributors |
| maintainers_list          | String  | Semicolon-separated maintainers (see below) |
| maintainers_count         | Integer | Number of maintainers |
| active_maintainers_list   | String  | Maintainers who committed in the last 6 months |
| active_maintainers_count  | Integer | Number of active maintainers |
| maintainers_source        | String  | `collaborators` (write access verified) or `committers` (estimate, see below) |
| has_active_maintainers    | Boolean | At least one active maintainer |
| maintenance_status        | String  | Active / Inactive / Abandoned / Concept / Archived (see below) |
| avg_pr_merge_days         | Float   | Average days from opening a PR to merging it |
| days_since_last_activity  | Float   | Days since the newest human commit on the default branch or the newest issue/PR opened by a person |

## Non-Packages Audit (`04_audit_non_packages.jl`)

**Target:** every other repository in the organization (websites, tutorials, tools)
**Output:** `data/results/audit_non_packages.csv`

Same meaning as the package columns of the same name:
`repo_name`, `github_repo_url`, `is_fork`, `is_archived`, `has_license`,
`license_type`, `pushed_at`, `stars`, `releases_count`, the issue and PR
columns, the `readme_*` columns, the contributor and maintainer columns,
`maintainers_source`, `has_active_maintainers`, `maintenance_status`,
`avg_pr_merge_days`, `days_since_last_activity`.

One difference: `has_ci_workflow` means **any** GitHub Actions workflow, since
these repos don't have Julia tests to run.

## Contributors Summary (`05_audit_contributors.jl`)

**Target:** everyone who committed to the organization's own repositories
(forks are skipped, since GitHub lists a fork's upstream authors as its contributors)
**Output:** `data/results/audit_contributors.csv`

| Metric Name           | Type    | Description |
| --------------------- | ------- | ----------- |
| login                 | String  | GitHub username |
| name                  | String  | Display name (falls back to the login) |
| num_repos_contributed | Integer | Number of organization repos contributed to |
| total_contributions   | Integer | Total commits across those repos |
| contributor_tier      | String  | Core / Regular / Occasional / One-time (see below) |
| is_bot                | Boolean | Account is a bot |
| repos_list            | String  | Semicolon-separated list of repos |
| profile_url           | String  | GitHub profile URL |

## Registry files (`02_discover_registry.jl`)

- `registry_packages.csv`: packages registered in General from an organization
  repository, with `uuid`, `registry_path`, `registry_repo_url`,
  `url_matches_org`, `registry_versions_count`, `latest_registered_version`.
- `registry_mismatches.csv`: packages where the registry URL differs from the
  organization repo, with a `reason`:
  - `outdated_registry_url`: the registry still has an old URL that GitHub
    redirects to this repo (e.g. after a transfer). The package counts as registered.
  - `registered_from_other_host`: the package is registered from another place
    (e.g. Codeberg) and this repo is a mirror: same package UUID in
    `Project.toml`, and not a GitHub fork. The package counts as registered.
  - `different_repository`: a different package with the same name is
    registered, or this repo is a fork of the registered one. This repo is
    **not** counted as registered.

## Definitions

### Maintainers

People with write access (push, maintain or admin) who committed in the most
recent 1–10 year window that has any such commits. Active maintainers committed
in the last 6 months. Bots and the organization account itself are ignored.

Reading write access needs a token with push access to the repositories. If the
token can't read it, the audit falls back to treating recent committers as
maintainers and sets `maintainers_source` to `committers`.

### Maintenance status

Checked in this order:

| Status    | Rule |
| --------- | ---- |
| Archived  | The repository is archived on GitHub |
| Concept   | Package only: no GitHub release and no registered version yet |
| Active    | At least one maintainer committed in the last 6 months |
| Inactive  | Has maintainers, none active, but activity within the last 540 days (~18 months) |
| Abandoned | No maintainers, or no activity for 540 days or more |

Non-package repos are never `Concept`: websites and tutorials don't usually
publish releases.

### Package maturity

Based on versions registered in the General registry. Julia packages are
released by registering a version, and many never create GitHub releases, so
GitHub releases alone undercount them.

| Tier                     | Rule |
| ------------------------ | ---- |
| Mature                   | Registered, 20 or more versions |
| Stable                   | Registered, 5–19 versions |
| Early Release            | Registered, 1–4 versions |
| Registered (No Releases) | Registered with no versions (shouldn't happen; kept as a fallback) |
| Not Registered           | Not in the General registry |

### Contributor tiers

| Tier       | Rule |
| ---------- | ---- |
| Core       | More than 500 contributions or more than 10 repos |
| Regular    | At least 100 contributions or at least 3 repos |
| Occasional | Everyone between Regular and One-time |
| One-time   | A single contribution to a single repo |

### Bots

An account is a bot if GitHub says so (`type: Bot`), its login ends in
`[bot]`, it's a well-known automation account (e.g. JuliaTagBot, fossabot), or
its login uses the `-bot` / `_bot` naming convention.
