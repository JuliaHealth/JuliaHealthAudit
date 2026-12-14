# scripts/audit/05_audit_contributors.jl
#
# Contributors across all of the organization's own repositories. Forks are
# skipped: GitHub reports a fork's upstream authors as its contributors, and
# they haven't contributed to this organization.

using CSV
using DataFrames

@isdefined(TARGET_ORG) || include("../utils.jl")

const CONTRIBUTORS_OUTPUT = "data/results/audit_contributors.csv"

function audit_contributors()
    org = TARGET_ORG
    println("Fetching repositories for org: $org")
    repo_data = github_paginate(org_repos_endpoint(org))
    isnothing(repo_data) && error("Could not list repositories for organization '$org'")

    repos = [String(r.name) for r in repo_data if json_get(r, :fork, false) != true]
    skipped = length(repo_data) - length(repos)
    println("Found $(length(repo_data)) repositories ($skipped fork(s) skipped)")

    contributors = Dict{String,Dict{Symbol,Any}}()
    failed = String[]
    for (idx, repo_name) in enumerate(repos)
        println("[$idx/$(length(repos))] $repo_name")
        data = try
            something(github_paginate("/repos/$org/$repo_name/contributors"), Any[])
        catch e
            @error "Failed to read contributors of $repo_name" exception = e
            push!(failed, repo_name)
            continue
        end
        for contributor in data
            login = json_get(contributor, :login)
            isnothing(login) && continue
            login = String(login)

            entry = get!(contributors, login) do
                Dict{Symbol,Any}(:contributions => 0, :repos => Set{String}(),
                    :is_bot => is_bot_account(login, json_get(contributor, :type, "User")))
            end
            entry[:contributions] += json_get(contributor, :contributions, 0)
            push!(entry[:repos], repo_name)
        end
    end

    !isempty(failed) && @warn "$(length(failed)) repo(s) left out of the contributor summary: $(join(failed, ", "))"
    println("Building results for $(length(contributors)) contributors..")

    results = []
    for (login, info) in contributors
        # The profile only supplies a display name; if it can't be read, use the login.
        profile = try
            github_request("/users/$login")
        catch e
            @warn "Could not read the profile of $login; using the login as the name" exception = e
            nothing
        end
        profile_name = json_get(profile, :name)
        display_name = (isnothing(profile_name) || isempty(strip(String(profile_name)))) ?
                       login : String(profile_name)

        is_bot = info[:is_bot] || is_bot_account(login, json_get(profile, :type, "User"))

        repos_contributed = sort(collect(info[:repos]))
        num_repos = length(repos_contributed)
        total = info[:contributions]

        push!(results, (
            login=login,
            name=display_name,
            num_repos_contributed=num_repos,
            total_contributions=total,
            contributor_tier=classify_contributor_tier(num_repos, total),
            is_bot=is_bot,
            repos_list=join(repos_contributed, "; "),
            profile_url="https://github.com/$login",
        ))
    end

    results_df = isempty(results) ?
                 DataFrame(login=String[], name=String[], num_repos_contributed=Int[],
        total_contributions=Int[], contributor_tier=String[], is_bot=Bool[],
        repos_list=String[], profile_url=String[]) :
                 DataFrame(results)
    sort!(results_df, [order(:total_contributions; rev=true), :login])

    mkpath(dirname(CONTRIBUTORS_OUTPUT))
    CSV.write(CONTRIBUTORS_OUTPUT, results_df)
    println("Saved to: $CONTRIBUTORS_OUTPUT")
end

audit_contributors()
