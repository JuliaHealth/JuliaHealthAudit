# scripts/audit/04_audit_non_packages.jl

using CSV
using DataFrames

@isdefined(TARGET_ORG) || include("../utils.jl")

const NON_PACKAGES_INPUT = "data/results/non_packages.csv"
const AUDIT_NONPACKAGES_OUTPUT = "data/results/audit_non_packages.csv"

function audit_non_package(row)
    repo_name = String(row.repo_name)
    repo_url = String(row.github_repo_url)

    owner, repo = parse_repo_url(repo_url)
    repo_info = get_repo_info(owner, repo)
    isnothing(repo_info) && error("repository $owner/$repo is not accessible")

    tree = get_tree(owner, repo, repo_info.default_branch)
    has_license = has_license_file(tree) || repo_info.license_type != "Unknown"
    has_ci = has_github_actions(tree)

    human_list, human_count, bot_list, bot_count = get_all_contributors_list(owner, repo)
    maint = get_maintainers_info(owner, repo)

    open_issues, closed_issues = get_issue_counts(owner, repo)
    prs = get_pr_stats(owner, repo)
    releases = get_releases_info(owner, repo)

    readme_info = assess_readme_completeness(get_readme_content(owner, repo))
    days_since_activity = get_last_activity_date(owner, repo, repo_info.default_branch).days_since_activity

    # Websites, tutorials and tools usually don't publish releases, so a
    # missing release doesn't make them a "Concept".
    maintenance_status = classify_maintenance_status(;
        archived=repo_info.archived,
        maintainers_count=maint.count,
        active_maintainers_count=maint.active_count,
        days_since_activity=days_since_activity,
        releases_count=releases.count,
        requires_release=false,
    )

    return (
        repo_name=repo_name,
        github_repo_url=repo_url,
        is_fork=repo_info.is_fork,
        is_archived=repo_info.archived,
        has_license=has_license,
        license_type=repo_info.license_type,
        pushed_at=repo_info.pushed_at,
        stars=repo_info.stars,
        releases_count=releases.count,
        open_issues_count=open_issues,
        closed_issues_count=closed_issues,
        issue_resolution_rate=resolution_rate(open_issues, closed_issues),
        open_prs_count=prs.open,
        closed_prs_count=prs.closed,
        pr_resolution_rate=resolution_rate(prs.open, prs.closed),
        readme_has_code_blocks=readme_info.has_code_blocks,
        readme_line_count=readme_info.readme_size,
        readme_has_install=readme_info.has_install,
        readme_has_usage=readme_info.has_usage,
        readme_has_contributing=readme_info.has_contributing,
        readme_lists_count=readme_info.lists_count,
        readme_links_count=readme_info.links_count,
        readme_code_blocks_count=readme_info.code_blocks_count,
        readme_badges_count=readme_info.badges_count,
        readme_sections_count=readme_info.sections_count,
        readme_completeness_score=readme_info.completeness_score,
        human_contributors_list=human_list,
        human_contributors_count=human_count,
        bot_contributors_list=bot_list,
        bot_contributors_count=bot_count,
        maintainers_list=maint.list,
        maintainers_count=maint.count,
        active_maintainers_list=maint.active_list,
        active_maintainers_count=maint.active_count,
        maintainers_source=maint.source,
        has_active_maintainers=maint.active_count > 0,
        maintenance_status=maintenance_status,
        has_ci_workflow=has_ci,
        avg_pr_merge_days=prs.avg_merge_days,
        days_since_last_activity=days_since_activity,
    )
end

function run_audit_non_packages()
    non_packages = CSV.read(NON_PACKAGES_INPUT, DataFrame; types=String)
    println("Auditing $(nrow(non_packages)) non-package repositories..\n")

    results = []
    failed = String[]
    for (idx, row) in enumerate(eachrow(non_packages))
        println("[$(idx)/$(nrow(non_packages))] Auditing: $(row.repo_name)")
        try
            push!(results, audit_non_package(row))
        catch e
            @error "Failed to audit $(row.repo_name)" exception = (e, catch_backtrace())
            push!(failed, String(row.repo_name))
        end
    end

    if nrow(non_packages) > 0 && isempty(results)
        error("No non-package repositories audited successfully")
    end
    !isempty(failed) && @warn "$(length(failed)) repo(s) could not be audited and are left out: $(join(failed, ", "))"

    audit_df = isempty(results) ? DataFrame() : DataFrame(results)
    mkpath(dirname(AUDIT_NONPACKAGES_OUTPUT))
    CSV.write(AUDIT_NONPACKAGES_OUTPUT, audit_df)

    println("\nDone. Audited $(nrow(audit_df)) non-package repositories")
    println("Saved to: $AUDIT_NONPACKAGES_OUTPUT")
end

run_audit_non_packages()
