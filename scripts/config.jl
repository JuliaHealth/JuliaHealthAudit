# scripts/config.jl
#
# Reads audit_config.toml. Kept separate from utils.jl so steps that don't call
# GitHub (like the report generator) can know the target organization without
# needing a token.

using TOML

const CONFIG_PATH = normpath(joinpath(@__DIR__, "..", "audit_config.toml"))

read_config() = isfile(CONFIG_PATH) ? TOML.parsefile(CONFIG_PATH) : Dict{String,Any}()

"""
    load_include_private()

Whether to audit private repositories (`include_private_repos` in
`audit_config.toml`). Defaults to false.
"""
function load_include_private()
    value = get(read_config(), "include_private_repos", false)
    value isa Bool || error("include_private_repos in audit_config.toml must be true or false")
    return value
end

"""
    org_repos_endpoint(org)

The API endpoint that lists the organization's repositories to audit.
"""
org_repos_endpoint(org) = "/orgs/$org/repos?type=" * (load_include_private() ? "all" : "public")

"""
    load_target_org()

Load target GitHub organization from `audit_config.toml`.
Defaults to JuliaHealth for backward compatibility.
"""
function load_target_org()
    config_path = CONFIG_PATH

    if isfile(config_path)
        try
            cfg = TOML.parsefile(config_path)
            config_org = strip(string(get(cfg, "target_org", "")))
            if !isempty(config_org)
                return String(config_org)
            end
        catch e
            @warn "Could not read $config_path, falling back to JuliaHealth" exception = e
        end
    end

    return "JuliaHealth"
end
