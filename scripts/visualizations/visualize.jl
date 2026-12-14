# scripts/visualizations/visualize.jl

using CSV
using DataFrames
using VegaLite

const VISUALIZATIONS_DIR = "data/visualizations"
mkpath(VISUALIZATIONS_DIR)

"""
    clear_old_charts(dir)

Delete the chart images from the previous run, so a chart that isn't made this
time (e.g. no non-package repos, or a different organization) doesn't linger
with stale data. Only `.png` files directly in `dir` are removed.
"""
function clear_old_charts(dir)
    old = filter(f -> endswith(lowercase(f), ".png"), readdir(dir))
    for f in old
        rm(joinpath(dir, f))
    end
    isempty(old) || println("Removed $(length(old)) chart(s) from the previous run")
end

clear_old_charts(VISUALIZATIONS_DIR)

"""
    top_rows(df, col, n)

The `n` rows with the highest `col` (fewer if the table is smaller), with
missing values ranked last.
"""
top_rows(df::DataFrame, col::Symbol, n::Int) =
    first(sort(df, col; rev=true, by=x -> coalesce(x, -Inf)), min(n, nrow(df)))

read_or_empty(path) = isfile(path) ? CSV.read(path, DataFrame) : DataFrame()

println("Loading audit data..")
packages_df = read_or_empty("data/results/audit_packages.csv")
nonpackages_df = read_or_empty("data/results/audit_non_packages.csv")
contributors_df = read_or_empty("data/results/audit_contributors.csv")
# Contributor charts are about people; bots are listed separately in the CSVs.
if hasproperty(contributors_df, :is_bot)
    contributors_df = filter(row -> coalesce(row.is_bot, false) !== true, contributors_df)
end

num_packages = nrow(packages_df)
num_nonpackages = nrow(nonpackages_df)

println("Loaded $num_packages packages and $num_nonpackages non-packages\n")

if num_packages > 0
    include("viz_packages.jl")
else
    println("No packages audited; skipping package charts")
end

if num_nonpackages > 0
    include("viz_nonpackages.jl")
else
    println("No non-package repositories audited; skipping non-package charts")
end

if nrow(contributors_df) > 0
    include("viz_contributors.jl")
else
    println("No contributors found; skipping contributor charts")
end

println("All visualizations generated successfully!")
println("Saved to: data/visualizations/")
