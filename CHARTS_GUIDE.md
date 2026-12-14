# Charts Guide

How to read the charts in [RESULTS.md](RESULTS.md). This guide applies to any
organization the audit is run on. The exact rules behind each metric are in
[AUDIT_DIMENSIONS.md](AUDIT_DIMENSIONS.md); this page explains what the charts
show and why they matter.

The audit splits an organization's repositories into:

- **Packages:** repositories whose name ends in `.jl`.
- **Non-packages:** everything else (websites, tutorials, tools, docs).
- **Contributors:** people who committed to the organization's own repositories
  (forks are skipped, and bots are left out of the contributor charts).

Package charts include every package repository, including forks and archived
ones. The Repository status charts show how many of those there are.

## Packages

### Standards and structure

**Which standards each package meets:** one row per package, one column per
check: `src/`, `test/`, `Project.toml`, license, standard layout, `docs/`,
test CI, coverage, CONTRIBUTING and CODE_OF_CONDUCT.

**Share of packages meeting each standard:** the same checks as percentages,
so the gaps across the organization are easy to spot.

A package **follows the standard layout** when it has all of: `src/`,
`Project.toml`, a license, `test/`, `docs/`, CI that runs the tests, Documenter
(`docs/make.jl`), and coverage uploads.

**Code formatter style:** the `style` set in `.JuliaFormatter.toml` (for example
`blue` or `sciml`; `default` if the file sets none), `runic` if CI runs
Runic.jl, or `none`. A consistent style makes code easier to read and review.

### Registry and maturity

**Registered in the General registry:** General is Julia's main package
registry; registered packages can be installed with `] add PackageName`. A
package counts as registered only when the registry entry points to this
repository, so a different package with the same name doesn't count. See
[registry files](AUDIT_DIMENSIONS.md#registry-files-02_discover_registryjl)
for the edge cases (moved repositories, mirrors, forks).

**Maturity tiers:** based on how many versions are registered in General.
Julia packages are released by registering a version, and many never create
GitHub releases, so registered versions are a better measure than GitHub
releases. Tiers: [package maturity](AUDIT_DIMENSIONS.md#package-maturity).

### Documentation and CI

**Documentation and community files:** share of packages with a `docs/`
directory, a `gh-pages` branch, Documenter (`docs/make.jl`), a CONTRIBUTING file
and a CODE_OF_CONDUCT file. Documentation is often the first thing people look
at when deciding whether to use a package.

**Packages with a gh-pages branch:** a rough sign that documentation is
deployed. It doesn't confirm the site is live.

**Test CI, coverage and standard layout:** three adoption rates side by side.

**Packages whose CI runs the tests:** CI counts only if a workflow runs the
test suite (`julia-actions/julia-runtest`, `Pkg.test`, or a Buildkite
pipeline). Workflows that only run TagBot or CompatHelper don't count.

**Packages that upload coverage:** coverage is uploaded to Codecov, Coveralls
or Codacy. This shows coverage is tracked, not how high it is.

### README completeness

Each README gets a score from 0 to 8, one point for each of:

- an install / getting started / setup heading
- a usage / examples / quick start / tutorial heading
- a contributing heading, or a link to CONTRIBUTING.md
- at least 3 list items
- at least 5 external links
- at least 2 code blocks
- at least 1 badge
- at least 4 `##` sections

The score measures structure, not quality: a short, clear README can score
lower than a long one.

### Activity and engagement

**Days since last activity:** days since the newest commit by a person on the
default branch, or the newest issue or PR opened by a person. Stars, forks and
bot activity don't count. A long gap can mean a package is stable and finished,
or that it's no longer looked after; read it together with maintenance status.

**GitHub releases per package** and **Top 15 by GitHub releases:** counts of
GitHub releases (usually created by TagBot). Packages registered without TagBot
can have zero here and still have many registered versions.

**Stars per package** and **Top 15 by stars:** GitHub stars, a rough signal of
interest.

**Human contributors per package** and **Top 15 by human contributors:** people
who committed to the default branch, bots excluded.

**Top 15 by monthly downloads** and **Top 15 by total downloads:** from
[juliapkgstats.com](https://juliapkgstats.com). Only registered packages have
downloads; a blank value means the service couldn't be reached during the run.

### Maintainers and maintenance status

**Maintainers vs active maintainers (top 15):** maintainers are people with
write access who committed recently; active maintainers committed in the last
6 months. A gap between the two bars shows a team that's thinner than it
looks. See [maintainers](AUDIT_DIMENSIONS.md#maintainers), including what
`maintainers_source = committers` means.

**Maintenance status:** Active, Inactive, Abandoned, Concept or Archived.
Rules: [maintenance status](AUDIT_DIMENSIONS.md#maintenance-status).

### Issues and pull requests

**Open vs closed issues** and **open vs closed PRs:** the 15 packages with the
most open issues (or PRs). Many open items next to few closed ones suggests a
review or triage backlog.

### Repository status

**Archived packages:** archived repositories are read-only.

**Forked packages:** forks of repositories owned elsewhere. They often follow
the upstream project rather than being developed here.

### Licensing

**Packages with a license:** a license file in the repository root, or a
license GitHub detects. Without a license, others can't legally reuse the code.

**License types:** the SPDX identifier GitHub detects (MIT, Apache-2.0,
BSD-3-Clause, ...). `Unknown` means GitHub couldn't detect one.

## Non-packages

### Non-package popularity and contributors

**Stars per repository** and **human contributors per repository:** every
non-package repository, sorted from highest to lowest.

### Non-package CI and licensing

**Repositories with GitHub Actions:** for non-packages any workflow counts,
since they don't have a Julia test suite to run.

**Repositories with a license**, **license present vs missing** and **license
types:** same rules as for packages.

### Non-package issues and pull requests

**Open vs closed issues** and **open vs closed PRs** for every non-package
repository.

### Non-package maintainers and maintenance status

Same as for packages, with one difference: websites and tutorials don't
usually publish releases, so non-packages are never marked Concept.

## Contributors

**Top contributors by total contributions:** the 30 people with the most
commits across the organization's repositories.

**Top contributors by number of repositories:** the 30 people who contributed
to the most repositories, a sign of broad involvement.

**How contributions are spread:** a histogram of contribution counts. A few very
tall bars on the left with a long tail usually means most work comes from a
small group.

**Contributor tiers:** Core, Regular, Occasional and One-time. Rules:
[contributor tiers](AUDIT_DIMENSIONS.md#contributor-tiers).

Contributions are commits on each repository's default branch, as reported by
GitHub. Reviews, issue triage and other work don't show up here.
