# scripts/audit/01_separate_packages.jl

using CSV
using DataFrames

@isdefined(TARGET_ORG) || include("../utils.jl")

const OUTPUT_PACKAGES = "data/results/packages.csv"
const OUTPUT_NONPACKAGES = "data/results/non_packages.csv"

function discover_org_repos(org::String)
    println("Discovering organization repositories for: $org")

    data = github_paginate(org_repos_endpoint(org))
    isnothing(data) && error("Could not list repositories for organization '$org'. Check target_org and the token.")

    repos = DataFrame(; name=String[], html_url=String[])
    for r in data
        push!(repos, (String(r.name), String(r.html_url)))
    end

    println("Discovered $(nrow(repos)) repositories in $org\n")
    return repos
end

is_package(name::AbstractString) = endswith(name, ".jl")

function separate_packages()
    org_repos = discover_org_repos(TARGET_ORG)

    packages_df = DataFrame(; package_name=String[], github_repo_url=String[])
    non_packages_df = DataFrame(; repo_name=String[], github_repo_url=String[])

    println("Separating packages from non-packages")
    for row in eachrow(org_repos)
        if is_package(row.name)
            push!(packages_df, (row.name, row.html_url))
        else
            push!(non_packages_df, (row.name, row.html_url))
        end
    end

    sort!(packages_df, :package_name)
    sort!(non_packages_df, :repo_name)

    mkpath("data/results")
    CSV.write(OUTPUT_PACKAGES, packages_df)
    CSV.write(OUTPUT_NONPACKAGES, non_packages_df)

    println("\nSeparation complete:")
    println("PACKAGES: $(nrow(packages_df)) -> $OUTPUT_PACKAGES")
    println("NON-PACKAGES: $(nrow(non_packages_df)) -> $OUTPUT_NONPACKAGES")
end

separate_packages()
