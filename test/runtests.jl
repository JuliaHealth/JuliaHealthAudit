# Offline tests for the audit helpers. No GitHub token or network needed.
# Run from the repository root:
#     julia --project=. test/runtests.jl

using Test
using HTTP
using Dates

# utils.jl requires a token at load time; a dummy one is fine for offline tests.
haskey(ENV, "GITHUB_TOKEN") || (ENV["GITHUB_TOKEN"] = "dummy-token-for-tests")
include(joinpath(@__DIR__, "..", "scripts", "utils.jl"))

# Load the report's chart list without writing RESULTS.md.
const SKIP_RESULTS_RUN = true
include(joinpath(@__DIR__, "..", "scripts", "report", "generate_results.jl"))

@testset "Audit helpers" begin
    @testset "bot detection" begin
        @test is_bot_account("dependabot[bot]")
        @test is_bot_account("github-actions[bot]")
        @test is_bot_account("JuliaTagBot")
        @test is_bot_account("fossabot")
        @test is_bot_account("bcbi-bot")
        @test is_bot_account("rhoggs-bot-test-account")
        @test is_bot_account("someone", "Bot")
        @test !is_bot_account("Talbot")
        @test !is_bot_account("abbott")
        @test !is_bot_account("botanist")
        @test !is_bot_account("kosuri-indu")
    end

    @testset "contributor tiers" begin
        @test classify_contributor_tier(1, 1) == "One-time"
        @test classify_contributor_tier(1, 5) == "Occasional"
        @test classify_contributor_tier(2, 1) == "Occasional"
        @test classify_contributor_tier(3, 5) == "Regular"
        @test classify_contributor_tier(1, 100) == "Regular"
        @test classify_contributor_tier(11, 1) == "Core"
        @test classify_contributor_tier(1, 501) == "Core"
    end

    @testset "maintenance status" begin
        base = (archived=false, maintainers_count=2, active_maintainers_count=1,
            days_since_activity=10.0, releases_count=3, requires_release=true)
        status(; kw...) = classify_maintenance_status(; merge(base, kw)...)

        @test status() == "Active"
        @test status(archived=true) == "Archived"
        @test status(releases_count=0) == "Concept"
        @test status(releases_count=0, requires_release=false) == "Active"
        @test status(active_maintainers_count=0) == "Inactive"
        @test status(active_maintainers_count=0, days_since_activity=600.0) == "Abandoned"
        @test status(active_maintainers_count=0, days_since_activity=missing) == "Abandoned"
        @test status(maintainers_count=0, active_maintainers_count=0) == "Abandoned"
    end

    @testset "package maturity" begin
        @test classify_package_maturity(false, 0) == "Not Registered"
        @test classify_package_maturity(true, 25) == "Mature"
        @test classify_package_maturity(true, 20) == "Mature"
        @test classify_package_maturity(true, 5) == "Stable"
        @test classify_package_maturity(true, 1) == "Early Release"
        @test classify_package_maturity(true, 0) == "Registered (No Releases)"
    end

    @testset "resolution rate" begin
        @test ismissing(resolution_rate(0, 0))
        @test resolution_rate(1, 3) == 75.0
        @test resolution_rate(0, 4) == 100.0
    end

    @testset "repository URLs" begin
        @test parse_repo_url("https://github.com/JuliaHealth/OMOPCDMCohortCreator.jl") ==
              ("JuliaHealth", "OMOPCDMCohortCreator.jl")
        @test parse_repo_url("https://github.com/JuliaHealth/DICOM.jl.git") == ("JuliaHealth", "DICOM.jl")
        @test parse_repo_url("https://github.com/JuliaHealth/DICOM.jl/") == ("JuliaHealth", "DICOM.jl")
        @test parse_repo_url("git@github.com:JuliaHealth/DICOM.jl.git") == ("JuliaHealth", "DICOM.jl")
        @test same_repo("https://github.com/juliahealth/dicom.jl.git", "https://github.com/JuliaHealth/DICOM.jl")
        @test !same_repo("https://github.com/Other/DICOM.jl.git", "https://github.com/JuliaHealth/DICOM.jl")
    end

    @testset "timestamps" begin
        @test parse_github_datetime("2024-05-01T12:34:56Z") == DateTime(2024, 5, 1, 12, 34, 56)
        @test isnothing(parse_github_datetime(nothing))
        @test isnothing(parse_github_datetime("not a date"))
    end

    @testset "json_get" begin
        obj = JSON3.read("""{"a": 1, "b": null, "c": {"d": "x"}}""")
        @test json_get(obj, :a) == 1
        @test isnothing(json_get(obj, :b))
        @test json_get(obj, :b, 0) == 0
        @test json_get(json_get(obj, :c), :d) == "x"
        @test isnothing(json_get(nothing, :a))
        @test json_get(nothing, :a, false) == false
    end

    @testset "CI and coverage detection" begin
        tagbot_only = Dict(".github/workflows/TagBot.yml" =>
            "uses: JuliaRegistries/TagBot@v1")
        runtest = Dict(".github/workflows/CI.yaml" =>
            "- uses: julia-actions/julia-runtest@v1")
        @test !has_test_ci([".github/workflows/TagBot.yml"], tagbot_only)
        @test has_test_ci([".github/workflows/CI.yaml"], runtest)
        @test has_test_ci([".buildkite/pipeline.yml"], Dict{String,String}())

        @test has_github_actions([".github/workflows/CI.yaml"])
        @test !has_github_actions(["docs/.github/workflows/CI.yml"])

        @test has_code_coverage(["codecov.yml"], Dict{String,String}())
        @test has_code_coverage([".github/.codecov.yml"], Dict{String,String}())
        @test has_code_coverage(String[], Dict("ci.yaml" => "uses: codecov/codecov-action@v5"))
        @test has_code_coverage(String[], Dict("ci.yml" => "coverallsapp/github-action@v2"))
        @test !has_code_coverage(["src/codecov.jl"], runtest)
    end

    @testset "community and license files" begin
        @test has_community_file_in(["CONTRIBUTING.md"], "CONTRIBUTING")
        @test has_community_file_in([".github/CONTRIBUTING.md"], "CONTRIBUTING")
        @test has_community_file_in(["docs/contributing.rst"], "CONTRIBUTING")
        @test !has_community_file_in(["docs/src/contributing.md"], "CONTRIBUTING")
        @test has_community_file_in([".github/CODE_OF_CONDUCT.md"], "CODE_OF_CONDUCT")

        @test has_license_file(["LICENSE"])
        @test has_license_file(["LICENSE.md"])
        @test has_license_file(["COPYING"])
        @test !has_license_file(["vendor/lib/LICENSE"])
    end

    @testset "README scoring" begin
        readme = """
        # MyPackage.jl

        [![CI](https://img.shields.io/badge/ci-passing.svg)](https://github.com/x/y)

        # Installation

        ```julia
        ] add MyPackage
        ```

        ## Usage

        ```julia
        using MyPackage
        ```
        """
        info = assess_readme_completeness(readme)
        @test info.has_install
        @test info.has_usage
        @test info.code_blocks_count == 2
        @test info.badges_count == 1
        @test assess_readme_completeness("").completeness_score == 0
    end

    @testset "configuration" begin
        # The committed config audits public repositories only.
        @test load_include_private() == false
        @test org_repos_endpoint("SomeOrg") == "/orgs/SomeOrg/repos?type=public"
        @test !isempty(load_target_org())
    end

    @testset "report and docs stay in sync" begin
        root = joinpath(@__DIR__, "..")
        @test github_anchor("Registry and maturity") == "registry-and-maturity"
        @test github_anchor("Registry files (`02_discover_registry.jl`)") == "registry-files-02_discover_registryjl"

        anchors_in(file) = Set(github_anchor(m.captures[1]) for m in
                               eachmatch(r"^#{1,6}\s+(.+?)\s*$"m, read(joinpath(root, file), String)))

        # Every group the report links to has a heading in the charts guide.
        guide_anchors = anchors_in("CHARTS_GUIDE.md")
        for group in CHART_SECTIONS
            @test github_anchor(group.guide) in guide_anchors
        end

        # Every link from the guide into AUDIT_DIMENSIONS.md points at a real heading.
        dimension_anchors = anchors_in("AUDIT_DIMENSIONS.md")
        guide_text = read(joinpath(root, "CHARTS_GUIDE.md"), String)
        for m in eachmatch(r"AUDIT_DIMENSIONS\.md#([\w-]+)", guide_text)
            @test m.captures[1] in dimension_anchors
        end

        # Every chart the chart scripts save is listed in the report.
        listed = Set(file for group in CHART_SECTIONS for (file, _) in group.charts)
        viz_dir = joinpath(root, "scripts", "visualizations")
        for f in readdir(viz_dir)
            for m in eachmatch(r"data/visualizations/([a-z0-9_]+\.png)", read(joinpath(viz_dir, f), String))
                @test m.captures[1] in listed
            end
        end
    end

    @testset "rate limit handling" begin
        reset = round(Int, time()) + 30
        limited = HTTP.Response(403, ["x-ratelimit-remaining" => "0", "x-ratelimit-reset" => string(reset)])
        wait = rate_limit_wait_seconds(limited)
        @test 25 <= wait <= 40

        @test rate_limit_wait_seconds(HTTP.Response(429, ["retry-after" => "5"])) == 5

        secondary = HTTP.Response(403, [], "You have exceeded a secondary rate limit")
        @test rate_limit_wait_seconds(secondary) == 60

        forbidden = HTTP.Response(403, [], "Must have push access to view repository collaborators.")
        @test isnothing(rate_limit_wait_seconds(forbidden))

        @test isnothing(rate_limit_wait_seconds(HTTP.Response(200, [])))
    end
end
