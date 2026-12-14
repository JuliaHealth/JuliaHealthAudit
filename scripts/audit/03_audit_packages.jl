# scripts/audit/03_audit_packages.jl

using CSV
using DataFrames

@isdefined(TARGET_ORG) || include("../utils.jl")

const PACKAGES_INPUT = "data/results/packages.csv"
const REGISTRY_PACKAGES = "data/results/registry_packages.csv"
const AUDIT_PACKAGES_OUTPUT = "data/results/audit_packages.csv"

function audit_package(row, registry_versions::Dict{String,Int})
    pkg_name = String(row.package_name)
    repo_url = String(row.github_repo_url)

    owner, repo = parse_repo_url(repo_url)
    repo_info = get_repo_info(owner, repo)
    isnothing(repo_info) && error("repository $owner/$repo is not accessible")

    tree_paths = get_tree(owner, repo, repo_info.default_branch)
    workflows = get_workflow_files(owner, repo, tree_paths)

    has_docs_dir = any(p -> startswith(p, "docs/"), tree_paths)
    has_src_dir = any(p -> startswith(p, "src/"), tree_paths)
    has_test_dir = any(p -> startswith(p, "test/"), tree_paths)
    has_ci = has_test_ci(tree_paths, workflows)
    code_coverage_config = has_code_coverage(tree_paths, workflows)
    has_gh_pages = has_gh_pages_branch(owner, repo)
    uses_documenter = "docs/make.jl" in tree_paths
    has_project_toml = "Project.toml" in tree_paths
    has_license = has_license_file(tree_paths) || repo_info.license_type != "Unknown"
    has_contributing = has_community_file(owner, tree_paths, "CONTRIBUTING")
    has_code_of_conduct = has_community_file(owner, tree_paths, "CODE_OF_CONDUCT")

    readme_info = assess_readme_completeness(get_readme_content(owner, repo))
    style_guide = detect_style_guide(owner, repo, tree_paths, workflows)

    human_list, human_count, bot_list, bot_count = get_all_contributors_list(owner, repo)
    maint = get_maintainers_info(owner, repo)

    open_issues, closed_issues = get_issue_counts(owner, repo)
    prs = get_pr_stats(owner, repo)
    releases = get_releases_info(owner, repo)
    days_since_activity = get_last_activity_date(owner, repo, repo_info.default_branch).days_since_activity

    pkg_name_clean = replace(pkg_name, r"\.jl$" => "")
    in_general_registry = haskey(registry_versions, pkg_name_clean)
    registry_versions_count = get(registry_versions, pkg_name_clean, 0)

    # A registered version is a release even without a GitHub release object.
    versions_released = max(releases.count, registry_versions_count)
    maintenance_status = classify_maintenance_status(;
        archived=repo_info.archived,
        maintainers_count=maint.count,
        active_maintainers_count=maint.active_count,
        days_since_activity=days_since_activity,
        releases_count=versions_released,
        requires_release=true,
    )
    package_maturity = classify_package_maturity(in_general_registry, registry_versions_count)

    # Downloads are only meaningful for packages installable from General.
    monthly_downloads, total_downloads = in_general_registry ?
                                         get_package_downloads(pkg_name) : (0, 0)

    follows_standard = all((
        has_src_dir,
        has_project_toml,
        has_license,
        has_test_dir,
        has_docs_dir,
        has_ci,
        uses_documenter,
        code_coverage_config,
    ))

    return (
        package_name=pkg_name,
        github_repo_url=repo_url,
        in_general_registry=in_general_registry,
        registry_versions_count=registry_versions_count,
        package_maturity=package_maturity,
        is_fork=repo_info.is_fork,
        is_archived=repo_info.archived,
        has_src_dir=has_src_dir,
        has_test_dir=has_test_dir,
        has_project_toml=has_project_toml,
        has_license=has_license,
        follows_standard_layout=follows_standard,
        has_docs_dir=has_docs_dir,
        has_gh_pages=has_gh_pages,
        uses_documenter=uses_documenter,
        has_contributing_md=has_contributing,
        has_code_of_conduct=has_code_of_conduct,
        has_ci_workflow=has_ci,
        has_github_actions=has_github_actions(tree_paths),
        has_code_coverage=code_coverage_config,
        releases_count=releases.count,
        latest_release_date=releases.latest_date,
        pushed_at=repo_info.pushed_at,
        stars=repo_info.stars,
        monthly_downloads=monthly_downloads,
        total_downloads=total_downloads,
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
        style_guide_type=style_guide,
        license_type=repo_info.license_type,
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
        avg_pr_merge_days=prs.avg_merge_days,
        days_since_last_activity=days_since_activity,
    )
end

function load_registry_versions()
    versions = Dict{String,Int}()
    if isfile(REGISTRY_PACKAGES)
        registry_df = CSV.read(REGISTRY_PACKAGES, DataFrame)
        for row in eachrow(registry_df)
            name = replace(String(row.package_name), r"\.jl$" => "")
            versions[name] = coalesce(row.registry_versions_count, 0)
        end
    else
        @warn "$REGISTRY_PACKAGES not found; every package will be reported as not registered"
    end
    return versions
end

function run_audit_packages()
    targets = CSV.read(PACKAGES_INPUT, DataFrame; types=String)
    println("Auditing $(nrow(targets)) packages..\n")

    registry_versions = load_registry_versions()

    results = []
    failed = String[]
    for (idx, row) in enumerate(eachrow(targets))
        println("[$(idx)/$(nrow(targets))] Auditing: $(row.package_name)")
        try
            push!(results, audit_package(row, registry_versions))
        catch e
            @error "Failed to audit $(row.package_name)" exception = (e, catch_backtrace())
            push!(failed, String(row.package_name))
        end
    end

    if nrow(targets) > 0 && isempty(results)
        error("No packages audited successfully")
    end
    !isempty(failed) && @warn "$(length(failed)) package(s) could not be audited and are left out: $(join(failed, ", "))"

    audit_df = isempty(results) ? DataFrame() : DataFrame(results)
    mkpath(dirname(AUDIT_PACKAGES_OUTPUT))
    CSV.write(AUDIT_PACKAGES_OUTPUT, audit_df)

    println("\nDone. Audited $(nrow(audit_df)) packages")
    println("Saved to: $AUDIT_PACKAGES_OUTPUT")
end

run_audit_packages()
