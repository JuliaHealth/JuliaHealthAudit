# scripts/utils.jl
#
# Shared helpers for every audit step. Each step does
#     @isdefined(TARGET_ORG) || include("../utils.jl")
# so this file is loaded once per Julia session, whether a step is run on its
# own or through scripts/main.jl.

using DotEnv
using HTTP
using Dates
using JSON3
using Base64
using TOML

const GITHUB_API = "https://api.github.com"

# Thresholds used across the audit. Kept in one place so every step agrees.
const ACTIVE_MAINTAINER_MONTHS = 6       # committed within this window => "active"
const ABANDONED_AFTER_DAYS = 540         # ~18 months with no activity
const MAINTAINER_LOOKBACK_YEARS = 10     # how far back to look for maintainers
const MAX_COMMIT_PAGES = 20              # up to 2000 commits per repo for maintainers
const MAX_RETRIES = 6

"""
    load_env_vars()

Load GITHUB_TOKEN from `.env` or the environment.
"""
function load_env_vars()
    try
        DotEnv.load!()
    catch
    end

    token = strip(get(ENV, "GITHUB_TOKEN", ""))
    token == "" && error("GITHUB_TOKEN not set (set it in .env or environment)")
    return String(token)
end

@isdefined(load_target_org) || include("config.jl")

const GITHUB_TOKEN = load_env_vars()
const TARGET_ORG = load_target_org()
const GITHUB_USER_AGENT = "$(TARGET_ORG)-Audit"

# ---------------------------------------------------------------------------
# HTTP / GitHub API
# ---------------------------------------------------------------------------

struct GitHubAPIError <: Exception
    endpoint::String
    status::Int
    message::String
end
Base.showerror(io::IO, e::GitHubAPIError) =
    print(io, "GitHub API request failed for $(e.endpoint) (status $(e.status)): $(e.message)")

github_headers() = [
    "User-Agent" => GITHUB_USER_AGENT,
    "Authorization" => "Bearer $GITHUB_TOKEN",
    "Accept" => "application/vnd.github+json",
    "X-GitHub-Api-Version" => "2022-11-28",
]

header_value(resp, name) = HTTP.header(resp, name, "")

"""
    rate_limit_wait_seconds(resp)

If `resp` is a rate-limit response, return how many seconds to wait before
retrying, else `nothing`. Follows GitHub's guidance: honour `retry-after` first,
then `x-ratelimit-reset` when `x-ratelimit-remaining` is 0, and otherwise wait
at least a minute for secondary rate limits.
"""
function rate_limit_wait_seconds(resp)
    resp.status in (403, 429) || return nothing

    retry_after = tryparse(Int, header_value(resp, "retry-after"))
    !isnothing(retry_after) && return max(retry_after, 1)

    if header_value(resp, "x-ratelimit-remaining") == "0"
        reset = tryparse(Int, header_value(resp, "x-ratelimit-reset"))
        if !isnothing(reset)
            return max(reset - round(Int, time()), 0) + 2
        end
        return 60
    end

    body = lowercase(String(copy(resp.body)))
    occursin("rate limit", body) && return 60

    return nothing  # a real "forbidden", not a rate limit
end

"""
    github_request(endpoint)

GET a GitHub API endpoint (path like `/repos/o/r` or a full URL).

- Returns the parsed JSON on success (an empty vector for 204 No Content).
- Returns `nothing` when the resource is not there or not visible to this
  token (403 forbidden, 404, 409 empty repository, 451).
- Waits and retries on rate limits, 5xx errors, and network errors.
- Throws `GitHubAPIError` for anything else (bad token, retries used up), so a
  failure is never silently recorded as "0" or "false".
"""
function github_request(endpoint)
    url = startswith(endpoint, "http") ? endpoint : "$GITHUB_API$endpoint"
    last_status = 0
    last_message = ""

    for attempt in 1:MAX_RETRIES
        resp = try
            HTTP.get(url, github_headers(); status_exception=false, retry=false,
                readtimeout=90, connect_timeout=30)
        catch e
            last_message = sprint(showerror, e)
            wait = min(2^attempt, 120)
            @warn "Network error on $endpoint (attempt $attempt/$MAX_RETRIES), retrying in $(wait)s" error = last_message
            sleep(wait)
            continue
        end

        status = resp.status
        last_status = status

        status == 200 && return JSON3.read(resp.body)
        status == 204 && return Any[]
        status in (404, 409, 410, 451) && return nothing

        wait = rate_limit_wait_seconds(resp)
        if !isnothing(wait)
            @warn "GitHub rate limit hit on $endpoint, waiting $(wait)s"
            sleep(wait)
            continue
        end

        status == 403 && return nothing
        status == 401 && throw(GitHubAPIError(endpoint, status, "bad credentials, check GITHUB_TOKEN"))

        last_message = String(copy(resp.body))
        if status >= 500 || status == 202  # 202: GitHub is still computing stats
            wait = min(2^attempt, 120)
            @warn "GitHub returned $status for $endpoint (attempt $attempt/$MAX_RETRIES), retrying in $(wait)s"
            sleep(wait)
            continue
        end

        throw(GitHubAPIError(endpoint, status, first(last_message, 300)))
    end

    throw(GitHubAPIError(endpoint, last_status, "gave up after $MAX_RETRIES attempts: $(first(last_message, 300))"))
end

"""
    github_paginate(endpoint; per_page=100, max_pages=typemax(Int))

Fetch every page of a list endpoint. Returns `nothing` if the first page is not
available (see `github_request`), otherwise a vector of all items.
"""
function github_paginate(endpoint; per_page=100, max_pages=typemax(Int))
    sep = occursin('?', endpoint) ? '&' : '?'
    items = Any[]
    for page in 1:max_pages
        data = github_request("$endpoint$(sep)per_page=$per_page&page=$page")
        if isnothing(data)
            page == 1 && return nothing
            break
        end
        append!(items, data)
        length(data) < per_page && break
    end
    return items
end

"""
    http_get_with_retry(url)

Plain GET for non-GitHub-API URLs (registry files, download stats).
Returns the response for 2xx/4xx, retries network errors and 5xx.
"""
function http_get_with_retry(url; attempts=4)
    last_err = nothing
    for attempt in 1:attempts
        try
            resp = HTTP.get(url; status_exception=false, retry=false, readtimeout=90,
                connect_timeout=30)
            resp.status < 500 && return resp
            last_err = "status $(resp.status)"
        catch e
            last_err = sprint(showerror, e)
        end
        attempt < attempts && sleep(2^attempt)
    end
    error("Request to $url failed after $attempts attempts: $last_err")
end

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

"""
    parse_repo_url(url)

Extract (owner, repo) from a GitHub URL (https or git@ form, with or without
`.git` or a trailing slash).
"""
function parse_repo_url(url)
    u = strip(String(url))
    u = replace(u, r"\.git$" => "")
    u = rstrip(u, '/')
    u = replace(u, r"^git@github\.com:" => "https://github.com/")
    parts = split(u, "/")
    length(parts) < 2 && error("Not a repository URL: $url")
    return String(parts[end-1]), String(parts[end])
end

"""
    same_repo(url_a, url_b)

True when two repository URLs point to the same owner/repo (case-insensitive).
"""
function same_repo(url_a, url_b)
    try
        oa, ra = parse_repo_url(url_a)
        ob, rb = parse_repo_url(url_b)
        return lowercase(oa) == lowercase(ob) && lowercase(ra) == lowercase(rb)
    catch
        return false
    end
end

"""
    parse_github_datetime(s)

Parse a GitHub timestamp such as `2024-05-01T12:34:56Z` into a UTC DateTime.
Returns `nothing` if `s` is missing or not a timestamp.
"""
function parse_github_datetime(s)
    (isnothing(s) || ismissing(s)) && return nothing
    str = String(string(s))
    length(str) < 19 && return nothing
    return tryparse(DateTime, str[1:19], dateformat"yyyy-mm-ddTHH:MM:SS")
end

days_between(earlier::DateTime, later::DateTime=now(UTC)) =
    Dates.value(later - earlier) / (1000 * 60 * 60 * 24)

"""
    json_get(obj, key, default=nothing)

Like `get`, but safe on `nothing`/non-objects and treats JSON `null` as absent.
"""
function json_get(obj, key, default=nothing)
    obj isa AbstractDict || return default
    value = get(obj, key, nothing)
    return isnothing(value) ? default : value
end

"""
    is_bot_account(login, api_type="User")

Decide whether a GitHub account is a bot. Uses the API's `type`, GitHub App
logins (`name[bot]`), a list of well-known automation accounts, and the
`-bot` / `_bot` naming convention. A plain substring match on "bot" is avoided
because it flags real people (e.g. "Talbot", "Abbott").
"""
const KNOWN_BOT_LOGINS = Set([
    "juliatagbot", "fossabot", "web-flow", "codecov-commenter", "renovate",
    "dependabot", "github-actions", "allcontributors", "pre-commit-ci",
    "copilot", "imgbot", "greenkeeper", "coveralls", "codecov-io",
])

function is_bot_account(login, api_type="User")
    l = lowercase(String(login))
    string(api_type) == "Bot" && return true
    endswith(l, "[bot]") && return true
    l in KNOWN_BOT_LOGINS && return true
    return occursin(r"(^|[-_])bot([-_]|$)", l)
end

# ---------------------------------------------------------------------------
# Repository data
# ---------------------------------------------------------------------------

"""
    get_repo_info(owner, repo)

Basic repository metadata. Returns `nothing` if the repo can't be read.
"""
function get_repo_info(owner, repo)
    data = github_request("/repos/$owner/$repo")
    isnothing(data) && return nothing

    license = json_get(data, :license)
    spdx = json_get(license, :spdx_id)
    license_type = if !isnothing(spdx) && spdx != "NOASSERTION"
        String(spdx)
    elseif !isnothing(license)
        String(json_get(license, :name, "Unknown"))
    else
        "Unknown"
    end

    pushed = json_get(data, :pushed_at)
    return (
        full_name=String(json_get(data, :full_name, "$owner/$repo")),
        stars=json_get(data, :stargazers_count, 0),
        pushed_at=isnothing(pushed) ? missing : String(pushed),
        archived=json_get(data, :archived, false),
        is_fork=json_get(data, :fork, false),
        default_branch=String(json_get(data, :default_branch, "main")),
        license_type=license_type,
    )
end

"""
    get_license_info(owner, repo)

License SPDX id (or name) as detected by GitHub, "Unknown" if none.
"""
function get_license_info(owner, repo)
    info = get_repo_info(owner, repo)
    return isnothing(info) ? "Unknown" : info.license_type
end

"""
    get_tree(owner, repo, branch)

All file paths in the repo's branch (recursive). Empty for an empty repo.
"""
function get_tree(owner, repo, branch)
    data = github_request("/repos/$owner/$repo/git/trees/$(HTTP.escapeuri(branch))?recursive=1")
    isnothing(data) && return String[]
    if json_get(data, :truncated, false) == true
        @warn "File tree for $owner/$repo is truncated by GitHub; some file checks may be incomplete"
    end
    return [String(item.path) for item in json_get(data, :tree, [])]
end

"""
    get_file_content(owner, repo, path)

Decoded text of a file, or `nothing` if it doesn't exist.
"""
function get_file_content(owner, repo, path)
    escaped = join(HTTP.escapeuri.(split(path, '/')), '/')
    data = github_request("/repos/$owner/$repo/contents/$escaped")
    (isnothing(data) || !(data isa JSON3.Object)) && return nothing
    content = json_get(data, :content, "")
    isempty(content) && return ""
    return String(base64decode(replace(String(content), "\n" => "")))
end

"""
    get_readme_content(owner, repo)

Decoded README text ("" if there is none).
"""
function get_readme_content(owner, repo)
    data = github_request("/repos/$owner/$repo/readme")
    isnothing(data) && return ""
    content = json_get(data, :content, "")
    isempty(content) && return ""
    return String(base64decode(replace(String(content), "\n" => "")))
end

"""
    root_file_matches(tree_paths, pattern)

True if a file directly in the repo root matches `pattern`.
"""
root_file_matches(tree_paths, pattern::Regex) =
    any(p -> !occursin('/', p) && occursin(pattern, p), tree_paths)

has_license_file(tree_paths) = root_file_matches(tree_paths, r"^(LICEN[CS]E|COPYING)"i)

"""
    get_workflow_files(owner, repo, tree_paths)

Contents of the GitHub Actions workflow files (`.github/workflows/*.yml|yaml`,
top level only, which is where GitHub looks for them). Dict path => text.
"""
function get_workflow_files(owner, repo, tree_paths)
    paths = filter(p -> occursin(r"^\.github/workflows/[^/]+\.ya?ml$"i, p), tree_paths)
    workflows = Dict{String,String}()
    for p in paths
        content = get_file_content(owner, repo, p)
        isnothing(content) || (workflows[p] = content)
    end
    return workflows
end

"""
    has_github_actions(tree_paths)

True if the repo has at least one GitHub Actions workflow file.
"""
has_github_actions(tree_paths) =
    any(p -> occursin(r"^\.github/workflows/[^/]+\.ya?ml$"i, p), tree_paths)

"""
    has_test_ci(tree_paths, workflows)

True if CI actually runs the package's tests: a GitHub Actions workflow using
`julia-actions/julia-runtest` or calling `Pkg.test` / `runtests.jl`, or a
Buildkite pipeline (used by several Julia orgs for GPU testing).
Workflows that only run TagBot or CompatHelper do not count.
"""
function has_test_ci(tree_paths, workflows)
    test_pattern = r"julia-actions/julia-runtest|Pkg\.test\s*\(|runtests\.jl"i
    any(content -> occursin(test_pattern, content), values(workflows)) && return true
    return any(p -> startswith(p, ".buildkite/"), tree_paths)
end

"""
    has_code_coverage(tree_paths, workflows)

True if coverage is uploaded to a coverage service: a Codecov / Coveralls /
Codacy config file, or a workflow that uploads to one of them.
"""
function has_code_coverage(tree_paths, workflows)
    config_pattern = r"^(\.github/)?\.?(codecov|coveralls|codacy)\.ya?ml$"i
    any(p -> occursin(config_pattern, p), tree_paths) && return true
    upload_pattern = r"codecov|coveralls|codacy"i
    return any(content -> occursin(upload_pattern, content), values(workflows))
end

"""
    detect_style_guide(owner, repo, tree_paths, workflows)

Formatter style: the `style` in `.JuliaFormatter.toml` ("default" if the file
has none), "runic" if CI runs Runic.jl, otherwise "none".
"""
function detect_style_guide(owner, repo, tree_paths, workflows=Dict{String,String}())
    if ".JuliaFormatter.toml" in tree_paths
        content = get_file_content(owner, repo, ".JuliaFormatter.toml")
        if !isnothing(content)
            try
                config = TOML.parse(content)
                return string(get(config, "style", "default"))
            catch
                @warn "Could not parse .JuliaFormatter.toml in $owner/$repo"
                return "default"
            end
        end
    end
    any(c -> occursin(r"runic"i, c), values(workflows)) && return "runic"
    return "none"
end

# Community files: GitHub looks in .github/, the root and docs/ (in that order),
# then falls back to the owner's public `.github` repository.
const _ORG_DEFAULT_TREES = Dict{String,Vector{String}}()

function org_default_tree(owner)
    get!(_ORG_DEFAULT_TREES, lowercase(owner)) do
        info = get_repo_info(owner, ".github")
        isnothing(info) ? String[] : get_tree(owner, ".github", info.default_branch)
    end
end

function has_community_file_in(tree_paths, basename::String)
    any(tree_paths) do p
        dir, file = dirname(p), basename_noext(p)
        dir in ("", ".github", "docs") && uppercase(file) == basename
    end
end
basename_noext(p) = splitext(Base.basename(p))[1]

"""
    has_community_file(owner, tree_paths, basename)

`basename` is "CONTRIBUTING" or "CODE_OF_CONDUCT". True if the repo has the
file in a place GitHub recognises, or the owner provides a default for it.
"""
function has_community_file(owner, tree_paths, basename::String)
    has_community_file_in(tree_paths, basename) && return true
    return has_community_file_in(org_default_tree(owner), basename)
end

# ---------------------------------------------------------------------------
# People
# ---------------------------------------------------------------------------

function commit_datetime(commit)
    info = json_get(commit, :commit)
    for key in (:author, :committer)
        d = parse_github_datetime(json_get(json_get(info, key), :date))
        isnothing(d) || return d
    end
    return nothing
end

const _COLLABORATOR_WARNING_SHOWN = Ref(false)

"""
    get_maintainers_info(owner, repo)

Maintainers are people with write access (push, maintain or admin) who
committed in the most recent 1..10 year window that has any such commits.
Active maintainers are those who committed in the last 6 months.

Reading collaborator permissions needs a token with push access to the repo.
Without it the committers are used as an estimate, and `source` says so.
"""
function get_maintainers_info(owner, repo)
    since = Dates.format(now(UTC) - Year(MAINTAINER_LOOKBACK_YEARS), "yyyy-mm-ddTHH:MM:SS") * "Z"
    commits = github_paginate("/repos/$owner/$repo/commits?since=$since"; max_pages=MAX_COMMIT_PAGES)

    last_commit = Dict{String,DateTime}()
    for commit in something(commits, Any[])
        date = commit_datetime(commit)
        isnothing(date) && continue
        for key in (:author, :committer)
            person = json_get(commit, key)
            login = json_get(person, :login)
            isnothing(login) && continue
            login = String(login)
            lowercase(login) == lowercase(owner) && continue
            is_bot_account(login, json_get(person, :type, "User")) && continue
            if !haskey(last_commit, login) || date > last_commit[login]
                last_commit[login] = date
            end
        end
    end

    collaborators = isempty(last_commit) ? Any[] :
                    github_paginate("/repos/$owner/$repo/collaborators?affiliation=all")
    verified = !isnothing(collaborators)
    if !verified && !_COLLABORATOR_WARNING_SHOWN[]
        _COLLABORATOR_WARNING_SHOWN[] = true
        @warn "Token cannot read collaborator permissions; maintainers are estimated from committers (maintainers_source = \"committers\")"
    end

    candidates = if verified
        writers = Set{String}()
        for c in collaborators
            perms = json_get(c, :permissions)
            if json_get(perms, :push, false) || json_get(perms, :maintain, false) || json_get(perms, :admin, false)
                push!(writers, String(c.login))
            end
        end
        filter(in(writers), collect(keys(last_commit)))
    else
        collect(keys(last_commit))
    end

    maintainers = String[]
    for years_back in 1:MAINTAINER_LOOKBACK_YEARS
        cutoff = now(UTC) - Year(years_back)
        maintainers = filter(l -> last_commit[l] >= cutoff, candidates)
        isempty(maintainers) || break
    end

    active_cutoff = now(UTC) - Month(ACTIVE_MAINTAINER_MONTHS)
    active = filter(l -> last_commit[l] >= active_cutoff, maintainers)

    sort!(maintainers; by=lowercase)
    sort!(active; by=lowercase)
    return (
        list=join(maintainers, "; "),
        count=length(maintainers),
        active_list=join(active, "; "),
        active_count=length(active),
        source=verified ? "collaborators" : "committers",
    )
end

"""
    get_all_contributors_list(owner, repo)

Human and bot contributors (by commits on the default branch).
"""
function get_all_contributors_list(owner, repo)
    data = something(github_paginate("/repos/$owner/$repo/contributors"), Any[])
    humans = String[]
    bots = String[]
    for c in data
        login = json_get(c, :login)
        isnothing(login) && continue
        if is_bot_account(login, json_get(c, :type, "User"))
            push!(bots, String(login))
        else
            push!(humans, String(login))
        end
    end
    return (join(humans, "; "), length(humans), join(bots, "; "), length(bots))
end

# ---------------------------------------------------------------------------
# Issues, PRs, releases, activity
# ---------------------------------------------------------------------------

"""
    get_issue_counts(owner, repo)

(open_issues, closed_issues), excluding pull requests.
"""
function get_issue_counts(owner, repo)
    items = something(github_paginate("/repos/$owner/$repo/issues?state=all"), Any[])
    open_count = 0
    closed_count = 0
    for item in items
        haskey(item, :pull_request) && continue
        json_get(item, :state) == "open" ? (open_count += 1) : (closed_count += 1)
    end
    return open_count, closed_count
end

"""
    get_pr_stats(owner, repo)

Open and closed PR counts plus the average days from opening to merge.
"""
function get_pr_stats(owner, repo)
    prs = something(github_paginate("/repos/$owner/$repo/pulls?state=all"), Any[])
    open_count = 0
    closed_count = 0
    merge_days = Float64[]
    for pr in prs
        if json_get(pr, :state) == "open"
            open_count += 1
            continue
        end
        closed_count += 1
        created = parse_github_datetime(json_get(pr, :created_at))
        merged = parse_github_datetime(json_get(pr, :merged_at))
        if !isnothing(created) && !isnothing(merged)
            d = days_between(created, merged)
            d >= 0 && push!(merge_days, d)
        end
    end
    avg = isempty(merge_days) ? missing : round(sum(merge_days) / length(merge_days); digits=2)
    return (open=open_count, closed=closed_count, avg_merge_days=avg)
end

"""
    resolution_rate(open, closed)

Percent closed, or `missing` when there is nothing to resolve (so "no issues"
isn't reported as "0% resolved").
"""
resolution_rate(open, closed) =
    open + closed > 0 ? round(100 * closed / (open + closed); digits=1) : missing

"""
    get_releases_info(owner, repo)

Number of published GitHub releases and the latest publish date.
"""
function get_releases_info(owner, repo)
    rels = something(github_paginate("/repos/$owner/$repo/releases"), Any[])
    published = filter(r -> json_get(r, :draft, false) != true, rels)
    dates = filter(!isnothing, [json_get(r, :published_at) for r in published])
    latest = isempty(dates) ? missing : String(maximum(String.(dates)))
    return (count=length(published), latest_date=latest)
end

get_releases_count(owner, repo) = get_releases_info(owner, repo).count
get_latest_release_date(owner, repo) = get_releases_info(owner, repo).latest_date

"""
    has_gh_pages_branch(owner, repo)

True if the repository has a `gh-pages` branch.
"""
has_gh_pages_branch(owner, repo) =
    !isnothing(github_request("/repos/$owner/$repo/branches/gh-pages"))

"""
    get_last_activity_date(owner, repo, branch)

Days since the latest human activity: the newest commit on the default branch
by a non-bot author, or the newest issue/PR opened by a non-bot user.
Stars and forks don't count as activity.
"""
function get_last_activity_date(owner, repo, branch="")
    dates = DateTime[]

    branch_query = isempty(branch) ? "" : "sha=$(HTTP.escapeuri(branch))&"
    commits = github_request("/repos/$owner/$repo/commits?$(branch_query)per_page=30")
    if !isnothing(commits) && !isempty(commits)
        human = findfirst(commits) do c
            author = json_get(c, :author)
            login = json_get(author, :login)
            isnothing(login) || !is_bot_account(login, json_get(author, :type, "User"))
        end
        chosen = isnothing(human) ? nothing : commits[human]
        d = isnothing(chosen) ? nothing : commit_datetime(chosen)
        isnothing(d) || push!(dates, d)
    end

    issues = github_request("/repos/$owner/$repo/issues?state=all&sort=created&direction=desc&per_page=30")
    if !isnothing(issues)
        for item in issues
            user = json_get(item, :user)
            login = json_get(user, :login)
            (isnothing(login) || is_bot_account(login, json_get(user, :type, "User"))) && continue
            d = parse_github_datetime(json_get(item, :created_at))
            isnothing(d) || push!(dates, d)
            break
        end
    end

    days_since = isempty(dates) ? missing : round(days_between(maximum(dates)); digits=1)
    return (days_since_activity=days_since,)
end

# ---------------------------------------------------------------------------
# Classification
# ---------------------------------------------------------------------------

"""
    classify_maintenance_status(; archived, maintainers_count, active_maintainers_count,
                                  days_since_activity, releases_count, requires_release)

- Archived:  the repository is archived on GitHub.
- Concept:   a package with no release yet (only when `requires_release`).
- Active:    at least one maintainer committed in the last 6 months.
- Inactive:  has maintainers, none active, but activity within ~18 months.
- Abandoned: no maintainers, or no activity for ~18 months or more.
"""
function classify_maintenance_status(; archived::Bool, maintainers_count::Int,
    active_maintainers_count::Int, days_since_activity, releases_count::Int,
    requires_release::Bool)
    archived && return "Archived"
    requires_release && releases_count < 1 && return "Concept"
    active_maintainers_count > 0 && return "Active"
    days = ismissing(days_since_activity) ? Inf : days_since_activity
    maintainers_count > 0 && days < ABANDONED_AFTER_DAYS && return "Inactive"
    return "Abandoned"
end

"""
    classify_package_maturity(in_registry, versions_count)

Maturity tier from the number of versions registered in the General registry.
"""
function classify_package_maturity(in_registry::Bool, versions_count::Int)
    !in_registry && return "Not Registered"
    versions_count >= 20 && return "Mature"
    versions_count >= 5 && return "Stable"
    versions_count >= 1 && return "Early Release"
    return "Registered (No Releases)"
end

"""
    classify_contributor_tier(nrepos, total)

- Core:       more than 500 contributions or more than 10 repos
- Regular:    at least 100 contributions or at least 3 repos
- Occasional: anything between Regular and One-time
- One-time:   a single contribution to a single repository
"""
function classify_contributor_tier(nrepos::Int, total::Int)
    (total > 500 || nrepos > 10) && return "Core"
    (total >= 100 || nrepos >= 3) && return "Regular"
    (total <= 1 && nrepos <= 1) && return "One-time"
    return "Occasional"
end

# ---------------------------------------------------------------------------
# README and downloads
# ---------------------------------------------------------------------------

function assess_readme_completeness(readme_content)
    isempty(readme_content) && return (
        has_install=false, has_usage=false, has_contributing=false,
        lists_count=0, links_count=0, code_blocks_count=0,
        badges_count=0, sections_count=0, readme_size=0,
        completeness_score=0, has_code_blocks=false
    )

    content_lower = lowercase(readme_content)
    lines = split(readme_content, '\n')
    readme_size = length(lines)

    has_install = occursin(r"^#{1,6}\s*(install|getting\s+started|setup)"im, readme_content)
    has_usage = occursin(r"^#{1,6}\s*(usage|examples?|quick\s*start|tutorial|first\s*run)"im, readme_content)
    has_contributing = occursin(r"^#{1,6}\s*contribut"im, readme_content) ||
                       occursin("contributing.md", content_lower)

    lists_count = count(r"^[\s]*[-*+]\s+"m, readme_content) +
                  count(r"^[\s]*\d+\.\s+"m, readme_content)

    links_count = count(r"\]\(https?://"i, readme_content)

    code_blocks_count = count(r"^\s*```"m, readme_content) ÷ 2
    has_code_blocks = code_blocks_count > 0
    badges_count = count(r"(\[!\[\]\[.*?\]\](?:\[.*?\])?|\[!\[.*?\]\(.*?\)\])"i, readme_content)

    sections_count = count(r"^##\s+"m, readme_content)

    score = 0
    has_install && (score += 1)
    has_usage && (score += 1)
    has_contributing && (score += 1)
    (lists_count >= 3) && (score += 1)
    (links_count >= 5) && (score += 1)
    (code_blocks_count >= 2) && (score += 1)
    (badges_count >= 1) && (score += 1)
    (sections_count >= 4) && (score += 1)

    return (
        has_install=has_install,
        has_usage=has_usage,
        has_contributing=has_contributing,
        lists_count=lists_count,
        links_count=links_count,
        code_blocks_count=code_blocks_count,
        badges_count=badges_count,
        sections_count=sections_count,
        readme_size=readme_size,
        completeness_score=score,
        has_code_blocks=has_code_blocks
    )
end

"""
    get_package_downloads(package_name)

Monthly and total downloads from juliapkgstats.com, as (monthly, total).
Returns (0, 0) for a package the service doesn't know, and `missing`s (with a
warning) if the service can't be reached, so an outage isn't read as "nobody
downloads this".
"""
function get_package_downloads(package_name)
    pkg = replace(package_name, r"\.jl$" => "")
    results = Union{Int,Missing}[]
    for kind in ("monthly_downloads", "total_downloads")
        url = "https://juliapkgstats.com/api/v1/$kind/$pkg"
        value = try
            resp = http_get_with_retry(url)
            if resp.status == 200
                data = JSON3.read(resp.body)
                parse(Int, replace(string(get(data, :total_requests, "0")), "," => ""))
            elseif resp.status == 404
                0
            else
                @warn "juliapkgstats returned $(resp.status) for $pkg ($kind)"
                missing
            end
        catch e
            @warn "Could not fetch $kind for $pkg" exception = e
            missing
        end
        push!(results, value)
    end
    return (results[1], results[2])
end
