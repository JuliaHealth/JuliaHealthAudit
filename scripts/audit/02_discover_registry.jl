# scripts/audit/02_discover_registry.jl
#
# Finds which of the organization's packages are registered in the General
# registry. A name match alone is not enough: a different package with the same
# name may be registered from another repository. A package counts as
# registered only when the registry's repo URL is this repository, either
# directly or through a GitHub redirect (e.g. after a repo transfer).

using TOML
using CSV
using DataFrames

@isdefined(TARGET_ORG) || include("../utils.jl")

const REGISTRY_BASE_URL = "https://raw.githubusercontent.com/JuliaRegistries/General/master"
const REGISTRY_PACKAGES_OUTPUT = "data/results/registry_packages.csv"
const MISMATCH_PACKAGES_OUTPUT = "data/results/registry_mismatches.csv"

function fetch_registry_toml(path::String)
    url = "$REGISTRY_BASE_URL/$path"
    resp = http_get_with_retry(url)
    resp.status == 200 || error("Could not fetch $url (status $(resp.status))")
    return TOML.parse(String(resp.body))
end

"""
    registry_versions(registry_path)

(versions_count, latest_version) from the package's Versions.toml. Yanked
versions are still counted: they were released.
"""
function registry_versions(registry_path::String)
    versions = fetch_registry_toml("$registry_path/Versions.toml")
    isempty(versions) && return (0, "")
    parsed = [v for v in (tryparse(VersionNumber, k) for k in keys(versions)) if !isnothing(v)]
    latest = isempty(parsed) ? "" : string(maximum(parsed))
    return (length(versions), latest)
end

"""
    resolves_to(registry_url, org_repo_url)

True if the registry URL points at the org repository, directly or after
GitHub follows a rename/transfer redirect.
"""
function resolves_to(registry_url::String, org_repo_url::String)
    same_repo(registry_url, org_repo_url) && return true
    occursin("github.com", lowercase(registry_url)) || return false
    owner, repo = try
        parse_repo_url(registry_url)
    catch
        return false
    end
    info = get_repo_info(owner, repo)
    isnothing(info) && return false
    org_owner, org_repo = parse_repo_url(org_repo_url)
    return lowercase(info.full_name) == lowercase("$org_owner/$org_repo")
end

"""
    is_same_package_mirror(org_repo_url, registry_uuid)

True when the org repository holds the same package as the registry entry (same
UUID in its Project.toml) and is not a GitHub fork. This covers packages that
are developed elsewhere (e.g. Codeberg) and mirrored into the organization.
A fork with the same UUID is a copy of someone else's registered package, so it
doesn't count.
"""
function is_same_package_mirror(org_repo_url::String, registry_uuid::String)
    owner, repo = parse_repo_url(org_repo_url)
    info = get_repo_info(owner, repo)
    (isnothing(info) || info.is_fork) && return false
    content = get_file_content(owner, repo, "Project.toml")
    isnothing(content) && return false
    project = try
        TOML.parse(content)
    catch
        return false
    end
    return lowercase(string(get(project, "uuid", ""))) == lowercase(registry_uuid)
end

function discover_registry()
    org_repos = CSV.read("data/results/packages.csv", DataFrame; types=String)

    strip_jl(name) = replace(String(name), r"\.jl$" => "")
    org_package_urls = Dict(strip_jl(row.package_name) => String(row.github_repo_url)
                            for row in eachrow(org_repos))

    println("Discovering $TARGET_ORG packages in the General registry")
    println("Loading Registry.toml...")
    registry_toml = fetch_registry_toml("Registry.toml")

    pkg_entries = Dict{String,Tuple{String,String}}()  # name => (uuid, path)
    for (uuid, pkg_info) in get(registry_toml, "packages", Dict())
        pkg_entries[pkg_info["name"]] = (uuid, pkg_info["path"])
    end

    registry_packages = DataFrame(;
        package_name=String[],
        uuid=String[],
        registry_path=String[],
        registry_repo_url=String[],
        url_matches_org=Bool[],
        registry_versions_count=Int[],
        latest_registered_version=String[],
    )

    mismatch_packages = DataFrame(;
        package_name=String[], org_repo_url=String[], registry_repo_url=String[],
        reason=String[],
    )

    println("\nChecking $TARGET_ORG packages against the General registry")
    for package_name in sort(collect(keys(org_package_urls)))
        haskey(pkg_entries, package_name) || continue

        uuid, registry_path = pkg_entries[package_name]
        org_repo_url = org_package_urls[package_name]
        package_toml = fetch_registry_toml("$registry_path/Package.toml")
        registry_repo_url = String(get(package_toml, "repo", ""))

        exact = same_repo(registry_repo_url, org_repo_url)
        if !exact
            reason = if resolves_to(registry_repo_url, org_repo_url)
                "outdated_registry_url"
            elseif is_same_package_mirror(org_repo_url, uuid)
                "registered_from_other_host"
            else
                "different_repository"
            end
            push!(mismatch_packages, (package_name, org_repo_url, registry_repo_url, reason))
            # Same name but a different package: this repo is not the registered one.
            reason == "different_repository" && continue
        end

        versions_count, latest_version = registry_versions(registry_path)
        push!(registry_packages, (package_name, uuid, registry_path, registry_repo_url,
            exact, versions_count, latest_version))
    end

    sort!(registry_packages, :package_name)
    sort!(mismatch_packages, :package_name)

    mkpath(dirname(REGISTRY_PACKAGES_OUTPUT))
    CSV.write(REGISTRY_PACKAGES_OUTPUT, registry_packages)
    CSV.write(MISMATCH_PACKAGES_OUTPUT, mismatch_packages)

    println("\nRegistry discovery complete:")
    println("Found $(nrow(registry_packages)) $TARGET_ORG packages in the General registry")
    println("Registry URL mismatches: $(nrow(mismatch_packages))")
    println("Saved to: $REGISTRY_PACKAGES_OUTPUT and $MISMATCH_PACKAGES_OUTPUT")
end

discover_registry()
