# scripts/report/generate_results.jl
#
# Writes RESULTS.md from the audit CSVs and the charts in data/visualizations.
# It only lists charts that exist, so it fits whatever organization was audited.
# What each chart means is explained in CHARTS_GUIDE.md; exact rules are in
# AUDIT_DIMENSIONS.md.

using CSV
using DataFrames
using Dates

@isdefined(load_target_org) || include(joinpath(@__DIR__, "..", "config.jl"))

const RESULTS_OUTPUT = "RESULTS.md"
const CHARTS_DIR = "data/visualizations"
const GUIDE_FILE = "CHARTS_GUIDE.md"

"""
    CHART_SECTIONS

Every chart the pipeline can make, grouped the same way as CHARTS_GUIDE.md.
Each group's `guide` heading must exist in CHARTS_GUIDE.md (checked by the tests).
"""
const CHART_SECTIONS = [
    (section="Packages", guide="Standards and structure", charts=[
        ("packages_standards_compliance.png", "Which standards each package meets"),
        ("packages_standards_percentages.png", "Share of packages meeting each standard"),
        ("packages_style_guide_distribution.png", "Code formatter style used"),
    ]),
    (section="Packages", guide="Registry and maturity", charts=[
        ("packages_registry_status.png", "Registered in the General registry"),
        ("packages_maturity_tiers.png", "Maturity tiers"),
    ]),
    (section="Packages", guide="Documentation and CI", charts=[
        ("packages_docs_audit_coverage.png", "Documentation and community files"),
        ("packages_github_pages_adoption.png", "Packages with a gh-pages branch"),
        ("packages_ci_status.png", "Test CI, coverage and standard layout"),
        ("packages_ci_adoption.png", "Packages whose CI runs the tests"),
        ("packages_code_coverage.png", "Packages that upload coverage"),
    ]),
    (section="Packages", guide="README completeness", charts=[
        ("packages_readme_completeness.png", "README completeness scores"),
    ]),
    (section="Packages", guide="Activity and engagement", charts=[
        ("packages_activity_recency.png", "Days since last activity"),
        ("packages_releases_distribution.png", "GitHub releases per package"),
        ("packages_stars_distribution.png", "Stars per package"),
        ("packages_contributors_distribution.png", "Human contributors per package"),
        ("packages_top15_stars.png", "Top 15 by stars"),
        ("packages_top15_monthly_downloads.png", "Top 15 by monthly downloads"),
        ("packages_top15_total_downloads.png", "Top 15 by total downloads"),
        ("packages_top15_contributors.png", "Top 15 by human contributors"),
        ("packages_top_releases.png", "Top 15 by GitHub releases"),
    ]),
    (section="Packages", guide="Maintainers and maintenance status", charts=[
        ("packages_maintainers_comparison.png", "Maintainers vs active maintainers (top 15)"),
        ("packages_maintenance_status.png", "Maintenance status"),
    ]),
    (section="Packages", guide="Issues and pull requests", charts=[
        ("packages_issues_comparison.png", "Open vs closed issues (top 15 by open issues)"),
        ("packages_prs_comparison.png", "Open vs closed PRs (top 15 by open PRs)"),
    ]),
    (section="Packages", guide="Repository status", charts=[
        ("packages_archive_status.png", "Archived packages"),
        ("packages_fork_status.png", "Forked packages"),
    ]),
    (section="Packages", guide="Licensing", charts=[
        ("packages_license_presence.png", "Packages with a license"),
        ("packages_license_types.png", "License types"),
    ]),
    (section="Non-packages", guide="Non-package popularity and contributors", charts=[
        ("nonpackages_all_stars.png", "Stars per repository"),
        ("nonpackages_all_contributors.png", "Human contributors per repository"),
    ]),
    (section="Non-packages", guide="Non-package CI and licensing", charts=[
        ("nonpackages_ci_adoption.png", "Repositories with GitHub Actions"),
        ("nonpackages_license_presence.png", "Repositories with a license"),
        ("nonpackages_license_status.png", "License present vs missing"),
        ("nonpackages_license_types.png", "License types"),
    ]),
    (section="Non-packages", guide="Non-package issues and pull requests", charts=[
        ("nonpackages_issues_comparison.png", "Open vs closed issues"),
        ("nonpackages_prs_comparison.png", "Open vs closed PRs"),
    ]),
    (section="Non-packages", guide="Non-package maintainers and maintenance status", charts=[
        ("nonpackages_maintainers_comparison.png", "Maintainers vs active maintainers"),
        ("nonpackages_maintenance_status.png", "Maintenance status"),
    ]),
    (section="Contributors", guide="Contributors", charts=[
        ("contributors_top_by_total.png", "Top contributors by total contributions"),
        ("contributors_top_by_repo_count.png", "Top contributors by number of repositories"),
        ("contributors_contribution_distribution.png", "How contributions are spread"),
        ("contributors_engagement_tiers.png", "Contributor tiers"),
    ]),
]

"""
    github_anchor(heading)

The anchor GitHub gives a Markdown heading: lowercase, punctuation removed,
spaces turned into hyphens.
"""
function github_anchor(heading::AbstractString)
    s = lowercase(strip(heading))
    s = replace(s, r"[^\p{L}\p{N}\s_-]" => "")
    return replace(s, r"\s" => "-")
end

read_or_empty(path) = isfile(path) ? CSV.read(path, DataFrame) : DataFrame()

count_true(df, col) =
    hasproperty(df, col) ? count(x -> coalesce(x, false) === true, df[!, col]) : 0

function count_value(df, col, value)
    hasproperty(df, col) || return 0
    return count(x -> !ismissing(x) && string(x) == value, df[!, col])
end

percent(part, whole) = whole == 0 ? "–" : "$(round(100 * part / whole; digits=1))%"

function summary_table(packages, non_packages, contributors)
    n_pkg = nrow(packages)
    n_np = nrow(non_packages)
    n_humans = hasproperty(contributors, :is_bot) ?
               count(x -> coalesce(x, false) !== true, contributors.is_bot) : nrow(contributors)

    rows = [
        ("Packages audited", string(n_pkg)),
        ("Registered in General", "$(count_true(packages, :in_general_registry)) ($(percent(count_true(packages, :in_general_registry), n_pkg)))"),
        ("Packages whose CI runs tests", "$(count_true(packages, :has_ci_workflow)) ($(percent(count_true(packages, :has_ci_workflow), n_pkg)))"),
        ("Packages with documentation (Documenter)", "$(count_true(packages, :uses_documenter)) ($(percent(count_true(packages, :uses_documenter), n_pkg)))"),
        ("Packages with an active maintainer", "$(count_true(packages, :has_active_maintainers)) ($(percent(count_true(packages, :has_active_maintainers), n_pkg)))"),
        ("Non-package repositories audited", string(n_np)),
        ("Human contributors", string(n_humans)),
    ]

    lines = ["| Metric | Value |", "| --- | --- |"]
    append!(lines, ["| $label | $value |" for (label, value) in rows])

    if n_pkg > 0 && hasproperty(packages, :maintenance_status)
        statuses = ["Active", "Inactive", "Abandoned", "Concept", "Archived"]
        push!(lines, "", "**Package maintenance status:** " *
                         join(["$s $(count_value(packages, :maintenance_status, s))" for s in statuses], " · "))
    end
    return join(lines, "\n")
end

function generate_results()
    org = load_target_org()
    packages = read_or_empty("data/results/audit_packages.csv")
    non_packages = read_or_empty("data/results/audit_non_packages.csv")
    contributors = read_or_empty("data/results/audit_contributors.csv")
    existing_charts = isdir(CHARTS_DIR) ? Set(readdir(CHARTS_DIR)) : Set{String}()

    generated = Dates.format(now(UTC), "yyyy-mm-dd HH:MM") * " UTC"
    out = String[]
    push!(out, "# $org Ecosystem Audit Results", "")
    push!(out, "<!-- This file is generated by scripts/report/generate_results.jl. Edits will be overwritten. -->", "")
    push!(out, "Audit of the **$org** GitHub organization, generated on $generated.", "")
    push!(out, "What each chart shows is explained in [$GUIDE_FILE]($GUIDE_FILE). " *
               "Exact definitions of every metric are in [AUDIT_DIMENSIONS.md](AUDIT_DIMENSIONS.md).", "")
    push!(out, "## Summary", "", summary_table(packages, non_packages, contributors), "")

    current_section = ""
    shown = 0
    for group in CHART_SECTIONS
        present = [(file, title) for (file, title) in group.charts if file in existing_charts]
        isempty(present) && continue
        if group.section != current_section
            push!(out, "## $(group.section)", "")
            current_section = group.section
        end
        push!(out, "### $(group.guide)", "")
        push!(out, "_How to read these: [$(group.guide)]($GUIDE_FILE#$(github_anchor(group.guide)))_", "")
        for (file, title) in present
            push!(out, "**$title**", "", "![$title]($CHARTS_DIR/$file)", "")
            shown += 1
        end
    end

    shown == 0 && push!(out, "_No charts were generated in this run._", "")

    write(RESULTS_OUTPUT, join(out, "\n"))
    println("Wrote $RESULTS_OUTPUT ($shown charts)")
end

# The tests load this file only to check CHART_SECTIONS, without writing anything.
(@isdefined(SKIP_RESULTS_RUN) && SKIP_RESULTS_RUN) || generate_results()
