# scripts/audit/generate_audit_lists.jl
#
# Writes quick-lookup CSVs to data/results/lists: for each check, which repos
# pass and which don't; for each category, which repos fall in it.

using CSV
using DataFrames

const PACKAGE_CSV = "data/results/audit_packages.csv"
const NONPACKAGE_CSV = "data/results/audit_non_packages.csv"
const CONTRIBUTORS_CSV = "data/results/audit_contributors.csv"
const OUTPUT_DIR = "data/results/lists"

const MAINTENANCE_STATUSES = ["Active", "Inactive", "Abandoned", "Concept", "Archived"]
const MATURITY_TIERS = ["Mature", "Stable", "Early Release", "Registered (No Releases)", "Not Registered"]
# Column names used in package_maturity.csv (kept from earlier versions).
const MATURITY_HEADERS = Dict(
    "Mature" => "mature", "Stable" => "stable", "Early Release" => "early_release",
    "Registered (No Releases)" => "registered_no_releases", "Not Registered" => "not_registered",
)
const CONTRIBUTOR_TIERS = ["Core", "Regular", "Occasional", "One-time"]

read_or_empty(path) = isfile(path) ? CSV.read(path, DataFrame) : DataFrame()

repo_name(row) = hasproperty(row, :package_name) ? string(row.package_name) : string(row.repo_name)

"""
    write_columns(path, columns)

Write an ordered list of `column_name => values` pairs as a CSV, padding
shorter columns with empty strings.
"""
function write_columns(path, columns::Vector{<:Pair})
    max_length = maximum((length(v) for (_, v) in columns); init=0)
    df = DataFrame()
    for (name, values) in columns
        padded = vcat(String.(values), fill("", max_length - length(values)))
        df[!, name] = padded
    end
    CSV.write(path, df)
end

"""
Repos where a yes/no check is true vs false, across every table that has it.
"""
function create_boolean_feature_csv(dfs, feature_col, output_file)
    true_repos = String[]
    false_repos = String[]
    for df in dfs
        hasproperty(df, feature_col) || continue
        for row in eachrow(df)
            push!(coalesce(row[feature_col], false) === true ? true_repos : false_repos, repo_name(row))
        end
    end
    write_columns(output_file, ["true" => true_repos, "false" => false_repos])
end

"""
Repos grouped by the value of a categorical column. Only tables that have the
column contribute: a non-package repo is never listed under a package-only
category.
"""
function create_categorical_feature_csv(dfs, feature_col, output_file; categories=String[],
    headers=Dict{String,String}())
    groups = Dict{String,Vector{String}}(c => String[] for c in categories)
    for df in dfs
        hasproperty(df, feature_col) || continue
        for row in eachrow(df)
            value = strip(string(coalesce(row[feature_col], "")))
            value = isempty(value) ? "none" : value
            push!(get!(groups, value, String[]), repo_name(row))
        end
    end
    order = vcat(categories, sort(setdiff(collect(keys(groups)), categories)))
    write_columns(output_file, [get(headers, c, c) => sort(groups[c]) for c in order])
end

function create_contributor_csvs(contributors_df)
    has_rows = nrow(contributors_df) > 0
    display(row) = string(coalesce(get(row, :name, missing), row.login))

    tiers = Dict(t => String[] for t in CONTRIBUTOR_TIERS)
    humans = String[]
    bots = String[]
    if has_rows
        for row in eachrow(contributors_df)
            if coalesce(row.is_bot, false) === true
                push!(bots, display(row))
                continue
            end
            push!(humans, display(row))
            tier = string(coalesce(row.contributor_tier, ""))
            haskey(tiers, tier) && push!(tiers[tier], display(row))
        end
    end

    column_names = Dict("Core" => "core", "Regular" => "regular", "Occasional" => "occasional",
        "One-time" => "one_time")
    write_columns(joinpath(OUTPUT_DIR, "contributors_categories.csv"),
        [column_names[t] => sort(tiers[t]) for t in CONTRIBUTOR_TIERS])
    write_columns(joinpath(OUTPUT_DIR, "human_bot_contributors.csv"),
        ["human_contributors" => sort(humans), "bot_contributors" => sort(bots)])
end

function create_list_csv(dfs, list_col, output_file)
    names_col = String[]
    lists = String[]
    for df in dfs
        hasproperty(df, list_col) || continue
        for row in eachrow(df)
            push!(names_col, repo_name(row))
            push!(lists, string(coalesce(row[list_col], "")))
        end
    end
    CSV.write(joinpath(OUTPUT_DIR, output_file),
        DataFrame("package_or_repo" => names_col, String(list_col) => lists))
end

function generate_audit_lists()
    mkpath(OUTPUT_DIR)

    packages = read_or_empty(PACKAGE_CSV)
    non_packages = read_or_empty(NONPACKAGE_CSV)
    both = [packages, non_packages]

    boolean_features = [
        :in_general_registry,
        :is_fork,
        :is_archived,
        :has_src_dir,
        :has_test_dir,
        :has_project_toml,
        :has_license,
        :follows_standard_layout,
        :has_docs_dir,
        :has_gh_pages,
        :uses_documenter,
        :has_contributing_md,
        :has_code_of_conduct,
        :has_ci_workflow,
        :has_code_coverage,
        :has_active_maintainers,
    ]
    for feature in boolean_features
        create_boolean_feature_csv(both, feature, joinpath(OUTPUT_DIR, "$(feature).csv"))
    end

    create_categorical_feature_csv(both, :style_guide_type, joinpath(OUTPUT_DIR, "style_guide.csv"))
    create_categorical_feature_csv(both, :license_type, joinpath(OUTPUT_DIR, "license.csv"))
    create_categorical_feature_csv([packages], :package_maturity,
        joinpath(OUTPUT_DIR, "package_maturity.csv"); categories=MATURITY_TIERS,
        headers=MATURITY_HEADERS)
    create_categorical_feature_csv(both, :maintenance_status,
        joinpath(OUTPUT_DIR, "maintenance_status.csv"); categories=MAINTENANCE_STATUSES)

    create_contributor_csvs(read_or_empty(CONTRIBUTORS_CSV))

    create_list_csv(both, :human_contributors_list, "contributors_list.csv")
    create_list_csv(both, :maintainers_list, "maintainers_list.csv")
    create_list_csv(both, :active_maintainers_list, "active_maintainers_list.csv")
end

generate_audit_lists()
