# Standard Package Directory Structure

This document defines the recommended directory structure for Julia packages, based on Julia best practices and the checks the ecosystem audit runs.

## Standard Structure (Recommended)

For packages that follow these standards:

```
YourPackage.jl/
├── .github/
│   └── workflows/
│       ├── CI.yml
│       ├── Documentation.yml
│       ├── Coverage.yml
│       └── FormatCheck.yml
├── docs/
│   ├── make.jl
│   ├── Project.toml
│   └── src/
│       ├── index.md
│       ├── getting-started.md
│       ├── api.md
│       ├── examples.md
│       └── assets/
│           └── logo.png (optional)
├── src/
│   ├── YourPackage.jl
│   ├── module1.jl
│   ├── module2.jl
│   └── utils.jl
├── test/
│   ├── runtests.jl
│   ├── test_module1.jl
│   └── test_module2.jl
├── .gitignore
├── .JuliaFormatter.toml
├── CODE_OF_CONDUCT.md
├── CONTRIBUTING.md
├── LICENSE
├── Project.toml
└── README.md
```

## Compliance Checklist

### Checked by the audit (standard layout)

The audit reports a package as following the **standard layout**
(`follows_standard_layout`) only when it has all of these:

- [ ] `src/` directory with main module file
- [ ] `Project.toml` with package metadata
- [ ] `LICENSE` file
- [ ] `test/` directory with tests
- [ ] `docs/` directory with documentation
- [ ] CI that runs the tests (e.g. `julia-actions/julia-runtest`; TagBot or CompatHelper alone doesn't count)
- [ ] Documenter.jl setup (`docs/make.jl`)
- [ ] Coverage uploaded to Codecov, Coveralls or Codacy

### Also recommended

The audit reports these separately; they aren't part of the standard layout check:

- [ ] Docs deployed to a `gh-pages` branch
- [ ] `README.md` with install, usage and contributing sections (see the README completeness score)
- [ ] `CONTRIBUTING.md`
- [ ] `CODE_OF_CONDUCT.md`
- [ ] `.JuliaFormatter.toml` (or another formatter, such as Runic.jl, run in CI)

## Resources

- [PkgTemplates.jl](https://github.com/JuliaCI/PkgTemplates.jl) - Package generator
- [BestieTemplate.jl](https://github.com/JuliaBesties/BestieTemplate.jl) - Modern template
- [Julia Package Documentation](https://pkgdocs.julialang.org/)
- [Audit results](../RESULTS.md) and [metric definitions](../AUDIT_DIMENSIONS.md)
