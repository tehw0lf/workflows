# GitHub Actions Workflows Documentation

This repository contains a comprehensive set of reusable GitHub Actions workflows for building, testing, and publishing various types of applications and libraries.

## 🚀 Quick Start

To use these workflows in your project, create a workflow file in your repository's `.github/workflows/` directory:

```yaml
name: CI/CD Pipeline

on:
  push:
    branches: [ main, develop ]
  pull_request:
    branches: [ main ]

jobs:
  build_and_deploy:
    uses: tehw0lf/workflows/.github/workflows/build-test-publish.yml@main
    permissions:
      actions: write        # Required for workflow management
      contents: write       # Required for GitHub releases
      packages: write       # Required for Docker/GHCR publishing
      security-events: write # Required for security scanning (SARIF uploads)
      issues: write         # Required by security-scan-source.yml (scan failure issue); see "Why are these permissions always required?"
      id-token: write       # REQUIRED - Always needed (currently for npm and crates.io Trusted Publishing and the SBOM attestation, planned for future OIDC integrations)
      attestations: write   # Required for SBOM provenance attestation (npm/yarn builds)
      pull-requests: write  # Required (npm audit auto-fix job of security-scan-source.yml)
    with:
      tool: npm
      lint: "run lint"
      test: "run test"
      build_branch: "run build" # builds on pull requests
      build_main: "run build"
      artifact_path: "dist"
      docker_meta: '[{"name":"my-app","file":"Dockerfile"}]'
      libraries: "lib1,lib2"
      library_path: "packages"
    secrets: inherit
```

**Important permissions:**
- **`id-token: write` is REQUIRED for all workflows** - Currently used for npm and Rust Trusted Publishing (no NPM_TOKEN or CARGO_REGISTRY_TOKEN needed; PyPI publishing is parked) and for the SBOM attestation, with plans to extend OIDC to other publishing workflows in the future
- **`security-events: write` is REQUIRED** - Enables SARIF uploads to GitHub Security tab for centralized vulnerability tracking
- **`issues: write` is REQUIRED** - `security-scan-source.yml` has a job that can open an issue when a scheduled scan fails; the job needs this permission whatever the `open_failure_issue` input is set to, so a caller that does not grant it fails at startup
- **`pull-requests: write` is REQUIRED** - `security-scan-source.yml` calls the npm audit auto-fix job, which needs this permission whatever `enable_npm_audit_autofix` or `tool` is set to, so a caller that does not grant it fails at startup
- Due to GitHub Actions limitations, these permissions must be set at the top-level calling workflow, regardless of which publishing workflows you use
- If using `release-it` for npm, add `.release-it.json` with `{"npm": {"skipChecks": true}}`

## 📋 Available Workflows

### 1. Universal Workflow (`build-test-publish.yml`)

The main orchestrator workflow that handles the complete CI/CD pipeline.

**Key Features:**
- ✅ Multi-language support (Node.js, Python, Rust, Go, Java, Gradle, Maven, Lua, Bash)
- ✅ **Triple-layer security scanning** (pre-build source + post-build artifacts + post-publish verification)
- ✅ Automated testing and building
- ✅ Multi-platform publishing (Docker, npm, PyPI (upload parked), crates.io, Maven Central, Firefox and Thunderbird add-ons)
- ✅ Conditional publishing based on the event (`push` only) and inputs

**Required Inputs:**
- _None._ All inputs are optional; `tool` selects the build system. Publishing is gated on `github.event_name` internally — do **not** pass an `event_name` input, it does not exist.

**Optional Inputs (complete):**

All 51 inputs are optional. Grouped by purpose; defaults are the workflow's own.

_Project & build_

| Input | Default | Description |
|---|---|---|
| `tool` | `none` | Build tool: `npm`, `yarn`, `uv`, `cargo`, `go`, `./gradlew`, `mvn`, `bash` |
| `root_dir` | `.` | Path to project root (set this for monorepos) |
| `head_ref` | `""` | Branch that triggered the run — pass `${{ github.head_ref }}` |
| `runner` | `ubuntu-latest` | Runner label for all jobs. Its default shell must be bash, because the command inputs (`install`, `format`, `lint`, `test`, `e2e`, `build_branch`, `build_main`, `post_build_script`, `docker_pre`, `release_pre`) run through `eval`; Windows runners are not supported |
| `install` | `""` | Install script |
| `format` | `""` | Format script |
| `lint` | `""` | Lint script |
| `test` | `""` | Test script |
| `e2e` | `""` | E2E test script |
| `build_branch` | `""` | Build script for every event other than `push`, such as `pull_request`. With `tool: npm` or `yarn` and an `artifact_path`, a pull request run from the same repository fails without a build that produces that path |
| `build_main` | `""` | Build script for `push` runs, on any branch |
| `post_build_script` | `""` | Script to run after the build step, for `push` runs only, on any branch |
| `artifact_path` | `""` | Path to build outputs to upload as an artifact |
| `csp_index_html` | `""` | Path to the built `index.html`, relative to `root_dir`; enables the CSP script hash check together with `csp_header_file` |
| `csp_header_file` | `""` | Path to the nginx header file with the `Content-Security-Policy`, relative to `root_dir`; enables the CSP script hash check together with `csp_index_html` |

_Docker publishing_

| Input | Default | Description |
|---|---|---|
| `docker_meta` | `""` | JSON array: `[{"name":"image","file":"Dockerfile"}]`. `file` is relative to the repository root, not to `root_dir`; the build context is the repository root |
| `docker_namespace` | `tehw0lf` | Docker namespace |
| `registry` | `ghcr.io` | Target registry |
| `platforms` | `linux/amd64,linux/arm64` | Comma-separated build platforms |
| `docker_pre` | `""` | Script to run in `root_dir` before the images are built: in the scan before publishing (on every event, also pull requests) and in the publish job. A non-zero exit fails the job; in the scan that blocks all publish jobs (see [§3](#3-docker-publishing-publish-docker-imageyml)) |

_npm publishing_

| Input | Default | Description |
|---|---|---|
| `libraries` | `""` | Comma-separated libraries to publish |
| `library_path` | `""` | Path to the libraries — **also gates whether the npm job runs at all** |
| `npm_namespace` | `@tehw0lf` | npm scope |
| `cyclonedx_ignore_npm_errors` | `false` | Pass `--ignore-npm-errors` during SBOM generation (needed with `overrides`) |

_Python, Rust, Firefox, GitHub releases_

| Input | Default | Description |
|---|---|---|
| `publish_python_libraries` | `false` | After the tag step, check that the `build` artifact exists when `artifact_path` is set (requires `tool: uv`; upload is parked, see §5) |
| `java_version` | `25` | JDK major version (Temurin) for `tool: ./gradlew` or `mvn`. JDK 25 needs Gradle 9.1+; with an older wrapper pass `java_version: "21"` |
| `go_version` | `""` | Go version for `tool: go`; empty reads it from `go.mod` |
| `rust_version` | `stable` | Rust toolchain version |
| `enable_clippy` | `true` | Run Clippy |
| `enable_rustfmt` | `true` | Run rustfmt check |
| `clippy_args` | `-- -D warnings` | Extra Clippy arguments |
| `cargo_features` | `""` | Features to enable, e.g. `async,network` |
| `cargo_dry_run` | `false` | Dry-run instead of publishing to crates.io |
| `publish_maven_central` | `false` | Publish to Maven Central (`tool: ./gradlew`, see §7) |
| `maven_central_dry_run` | `false` | Sign and publish to Maven Local only |
| `cargo_package_name` | `""` | Crate name (defaults to workspace name) |
| `cargo_publish_flags` | `""` | Extra flags for `cargo publish`; split at spaces, quotes and `$VAR` are not interpreted (several features: `--features a,b`) |
| `enable_lua` | `false` | Install a Lua interpreter. Independent of `tool` — provisions the interpreter without dispatching script inputs through it, so it can also add Lua to a `cargo` or `npm` build |
| `lua_version` | `5.4.8` | Lua version to install, e.g. `5.1.5` or `luajit-2.1`. Only used when `enable_lua` is set |
| `addon_api_url_prefix` | `https://addons.mozilla.org/api/v5` | Extension signing API. Set to `https://addons.thunderbird.net/api/v4` for ATN |
| `addon_channel` | `listed` | Extension target channel |
| `addon_approval_timeout` | `0` | Milliseconds to wait for AMO approval and the signed XPI. `0` succeeds once upload and validation pass — what listed add-ons need, since AMO never auto-signs them. Set a value only for unlisted add-ons. AMO only, ignored by ATN |
| `xpi_path` | `""` | Path to the packaged `.xpi` — gates the Firefox job |
| `publish_github_release` | `false` | Set to `true` to create a GitHub release |
| `release_pre` | `""` | Script to run before the release |
| `tag_prefix` | `""` | Prepended to the git tag and GitHub release name: `server-` gives `server-v1.5.0` (see §9). Docker tags are not affected |

_Security scanning_

Scanning always runs; there is no switch to turn it off.

| Input | Default | Description |
|---|---|---|
| `semgrep_rules` | `auto` | Ruleset: `auto`, `p/security-audit`, `p/owasp-top-ten`, `p/ci` |
| `npm_audit_omit_dev` | `false` | Skip dev dependencies (use when dev-only vulns have no fix) |
| `npm_audit_severity_threshold` | `moderate` | `low`, `moderate`, `high`, `critical` |
| `trivy_severity` | `MEDIUM,HIGH,CRITICAL` | Severity levels to report |
| `trivy_exit_code` | `1` | `0` = warn only, `1` = fail the build |

**Input types are enforced — never quote a boolean or number.** Every input is
declared `boolean`, `number` or `string`, and GitHub matches the caller's value
against that type **without coercion**. Passing `publish_github_release: "true"`
(a string) to a `boolean` input does not evaluate as true — it aborts the entire
run with `startup_failure` before a single job starts, and the log shows no
failing step because nothing ran.

```yaml
publish_github_release: true      # correct
publish_github_release: "true"    # startup_failure - the whole run is rejected
trivy_exit_code: 1                # correct
trivy_exit_code: "1"              # startup_failure
```

Booleans here are `publish_github_release`, `publish_python_libraries`,
`npm_audit_omit_dev`, `enable_clippy`,
`enable_rustfmt`, `enable_lua`, `cargo_dry_run`, `publish_maven_central`,
`maven_central_dry_run` and `cyclonedx_ignore_npm_errors`; numbers are
`trivy_exit_code` and (in `security-scan-dast.yml`) `max_duration_minutes`.
Note that `actionlint` does **not** catch this class of error — it accepts
mismatched types, unknown input names and all — so the first sign of trouble is a
run that dies at startup.

**Inputs that gate a job.** Several publishing jobs run only when a specific input is
non-empty, in addition to requiring a `push` event: `docker_meta` (Docker),
`library_path` (npm), `xpi_path` (Firefox/Thunderbird),
`artifact_path` **and** `publish_github_release: true` (GitHub release),
`tool: uv` **plus** `publish_python_libraries: true` (PyPI, which only checks
the build artifact and does not upload — see §5), `tool: cargo` alone
(crates.io), and `publish_maven_central: true` (Maven Central). Setting
`libraries` without `library_path` silently publishes nothing.

### 2. Test and Build (`test-and-build.yml`)

Core workflow for testing and building applications.

**Features:**
- ✅ Advanced dependency caching for faster builds (tool-specific cache keys)
- ✅ Multi-language toolchain setup
- ✅ Nx monorepo support
- ✅ Playwright E2E testing (supports .ts, .js, and .mjs config variants)
- ✅ Build output uploaded as the artifact `build` for downstream workflows when `artifact_path` is set
- ✅ Timeout protection (180 minutes)
- ✅ Optional CSP script hash check (`csp_index_html` + `csp_header_file`)

**CSP script hash check.** A hash in a `Content-Security-Policy` has to match the exact text of an inline script the build tool emits, and e2e runs against a dev server without the nginx headers, so a build tool update can break the deployed app unnoticed. When both inputs are set, a step after the build hashes every inline script and inline event handler (`on…=` attribute) of the built `index.html` and fails if an `add_header Content-Security-Policy` line in the header file does not allow it. The error names the `'sha256-…'` source to add.

- Setting only one input, a missing file, or a header file without an `add_header Content-Security-Policy` line fails the step. With neither set the step is skipped.
- Scripts are checked against `script-src-elem`, else `script-src`, else `default-src`; event handlers against `script-src-attr`, else the same chain, and they also need `'unsafe-hashes'`. If none of these directives exists, the policy does not restrict inline scripts and the step only prints a notice.
- `'unsafe-inline'` only counts when the directive has no hash, nonce or `'strict-dynamic'` source, because browsers ignore it otherwise.
- Data blocks (`<script type="application/json">` and the like), `<script type="speculationrules">` (it needs the `'inline-speculation-rules'` source, which is not checked), scripts with `src`, and anything inside `<template>` or `<noscript>` are not checked. With several `add_header Content-Security-Policy` lines, each is checked. In the quoted header value, `\"`, `\'` and `\\` are unescaped and `\t`, `\r`, `\n` become whitespace; any other backslash is kept as it is (the nginx rules for quoted strings).
- A hash in the used directives that matches nothing in the build gives a warning annotation and does not fail.
- Not covered: `style-src`, scripts injected at runtime, and a CSP set through `<meta>`.
- The check fails when `index.html` is missing, also on pull-request runs. If a caller's branch build may not build the app (for example `nx affected`), set the inputs on push runs only: `csp_index_html: ${{ github.event_name == 'push' && 'dist/app/browser/index.html' || '' }}` and the same pattern for `csp_header_file`.

### 3. Docker Publishing (`publish-docker-image.yml`)

Publishes Docker images to container registries.

**Features:**
- ✅ Multi-platform builds (linux/amd64, linux/arm64)
- ✅ Flexible registry support (GHCR, Docker Hub, private registries)
- ✅ Input validation for security
- ✅ Matrix builds for multiple images with fail-fast: false
- ✅ Tags the image `v<version>` besides `latest`, read from the same sources as the git tag (see [§9](#9-github-releases-release-githubyml)); a git ref name that starts with `vX.Y.Z` is the last resort. Only `latest` is published when no version is found, when `v<version>` is not a valid Docker tag (e.g. it contains `+`), or when the version tag already exists in the registry (it is not overwritten). The job fails for `tool: npm` / `yarn` without `package.json`, a `package.json` it reads from which `jq` cannot read `version`, and a version that contains a control character
- ✅ Reports `outcome` (`published` or `nothing-published`, the latter when `artifact_path` is set and the `build` artifact is missing); the workflow summary then shows "Nothing published" and does not list the run as a new artifact. A failed download of an existing artifact fails the job instead
- ✅ Timeout protection (30 minutes)

**`docker_pre`:** the command runs in `root_dir` before the images are built, both in the Docker scan before publishing ([§12](#12-security-scan-artifacts-security-scan-artifactsyml)) and in the publish job, so both build from the same prepared files.

- It also runs on pull requests and other non-push events, because the scan does; keep it free of effects outside the workspace (an upload, a notification).
- A non-zero exit fails the job, and in the scan that blocks all publish jobs. A script that ends with `[ -d dir ] && command` exits 1 when `dir` is missing; where that is not an error, write `if [ -d dir ]; then command; fi`.
- `DOCKER_VERSION_TAG` is available in the publish job only, not in the scan.
- It is skipped when `artifact_path` is set and the `build` artifact is missing; a failed download of an existing artifact fails the job instead.

### 4. NPM Libraries (`publish-npm-libraries.yml`)

Publishes Node.js libraries to npm registry using **Trusted Publishing** (Provenance).

**Features:**
- ✅ **Trusted Publishing**: No NPM_TOKEN required - uses OpenID Connect (OIDC)
- ✅ Version comparison to prevent duplicate publishes
- ✅ Multi-library support
- ✅ Security: Input sanitization and validation
- ✅ Dry-run validation (catches errors before publish)
- ✅ Reports `outcome` (`published`, `already-published` or `nothing-published`); the workflow summary shows "Already published" or "Nothing published" and does not list such a run as a new artifact. A missing `build` artifact is one reason for `nothing-published`; a failed download of an existing artifact fails the job instead
- ✅ Timeout protection (20 minutes)

**Important:** Requires `id-token: write` permission instead of NPM_TOKEN secret

### 5. Python Libraries (`publish-python-libraries.yml`)

> ⚠️ **Does not upload to PyPI right now — this is deliberate, not a defect.**
> The direct `uv publish` step was removed in March 2026 (`9283f81`) because
> PyPI's Trusted Publishing does not work for a package published *through* a
> reusable workflow. The step is parked, not abandoned: it goes back in once
> PyPI supports this, so leave `publish_python_libraries` wired up in callers
> that will want it.

**What it does today:** validates that the `build` artifact exists when
`artifact_path` is set. It runs after `set-git-tag.yml`, so a failing check does
not prevent the tag. The tag does not depend on `publish_python_libraries`
either: `set-git-tag.yml` runs on every push whose build and artifact scan
succeed, and tags the project version (see [§9](#9-github-releases-release-githubyml))
when it finds one and that tag does not exist yet. Publishing then happens in
*your* repository: add a workflow of its own that runs `uv publish` directly, so
the publish is not routed through a reusable workflow.

Trigger that workflow with `workflow_run` (`types: [completed]`) on the workflow
that calls the orchestrator, limited to your default branch (`branches`), and run
its job only when `github.event.workflow_run.conclusion` is `success` and
`github.event.workflow_run.event` is `push`. Check out
`github.event.workflow_run.head_sha`, because the checkout otherwise takes the
head of the default branch. This trigger also fires after a push that did not
change the version, so the workflow has to skip a version that is already on
PyPI. A trigger on tag push works only when the tag is pushed with other
credentials than the pipeline's: `set-git-tag.yml` pushes it with the default
`GITHUB_TOKEN`, which starts no workflow run.

So `publish_python_libraries: true` adds a check of the build artifact after the
tag step — not a PyPI upload. The job passing does **not** mean a release was
published.

**Features:**
- ✅ Explicit artifact validation with clear error messages
- ✅ Timeout protection (15 minutes)
- ⏸️ Trusted Publishing — parked upstream, see the note above

**Important:** `id-token: write` is still required; the job requests the token
even while the upload step is parked.

### 6. Rust/Cargo Crates (`publish-crates-io.yml`)

Publishes Rust crates to crates.io using **OIDC Trusted Publishing** (RFC 3691).

**Features:**
- ✅ **OIDC Trusted Publishing**: No CARGO_REGISTRY_TOKEN required - uses OpenID Connect
- ✅ Uses `rust-lang/crates-io-auth-action` for authentication
- ✅ Short-lived tokens (auto-revoked after workflow completion)
- ✅ Version deduplication via crates.io API
- ✅ Dry-run support for testing
- ✅ Reports `outcome` (`published`, `already-published` or `dry-run`); the workflow summary shows "Already published" or "Dry run" and does not list such a run as a new artifact
- ✅ Configurable Rustfmt and Clippy with custom arguments
- ✅ Cargo dependency caching (registry, git, target)
- ✅ Feature flag support (optional cargo features)
- ✅ Timeout protection (15 minutes)

**Important:** Requires `id-token: write` permission and Trusted Publisher configuration on crates.io

**Configuration:**
```yaml
with:
  tool: cargo
  rust_version: stable               # Toolchain version
  enable_rustfmt: true               # Run rustfmt checks
  enable_clippy: true                # Run clippy linting
  clippy_args: "-- -D warnings"      # Clippy arguments
  cargo_features: "async,network"    # Optional features

  enable_lua: true                   # Provision a Lua interpreter (independent of `tool`)
  lua_version: "5.1.5"               # Exact version to build
```


### 7. Maven Central (`publish-maven-central.yml`)

Publishes a Gradle project to Maven Central through the Central Portal.

- ✅ Signing and upload by the project's `com.vanniktech.maven.publish`
  plugin; credentials only ever as `ORG_GRADLE_PROJECT_*` environment variables
- ✅ Coordinates read from the generated POM, so the dedup check asks about
  exactly what would be uploaded
- ✅ Version deduplication via the Portal's `/api/v1/publisher/published`
- ✅ Snapshot versions rejected (the Portal publishes releases only)
- ✅ Dry run: sign and publish to Maven Local, no upload
- ✅ Missing secrets fail early with exit code 2, unsupported `tool` with 3
- ✅ Timeout protection (75 minutes)
- ⚠️ Gradle only; `mvn` is rejected until a repository needs it

`set_git_tag` reads the version from `gradle.properties` for `tool: ./gradlew`.

**Setup, once per namespace:** verify the namespace on central.sonatype.com,
create a user token, and create a GPG key whose public half is on a keyserver
(`gpg --keyserver keys.openpgp.org --send-keys <id>`).

**Configuration:**
```yaml
    with:
      tool: ./gradlew
      java_version: "25"
      publish_maven_central: true
    secrets:
      MAVEN_CENTRAL_USERNAME: ${{ secrets.MAVEN_CENTRAL_USERNAME }}  # user token name
      MAVEN_CENTRAL_PASSWORD: ${{ secrets.MAVEN_CENTRAL_PASSWORD }}  # user token password
      GPG_PRIVATE_KEY: ${{ secrets.GPG_PRIVATE_KEY }}                # gpg --export-secret-keys --armor <id>
      GPG_PASSPHRASE: ${{ secrets.GPG_PASSPHRASE }}
```

The project's `build.gradle.kts` needs the plugin and a complete POM:
```kotlin
plugins { id("com.vanniktech.maven.publish") version "0.37.0" }

mavenPublishing {
    publishToMavenCentral(automaticRelease = true)
    signAllPublications()
    pom { name = "..."; description = "..."; url = "..."; licenses { ... }; developers { ... }; scm { ... } }
}
```
Resolve the plugin from Maven Central (`pluginManagement { repositories { mavenCentral() } }`):
the Plugin Portal's marker stops at 0.13.0.
### 8. Firefox Extension (`publish-firefox-extension.yml`)

Publishes Firefox extensions to Mozilla Add-ons (AMO) and Thunderbird extensions to Thunderbird Add-ons (ATN).

**Features:**
- ✅ Automated packaging (XPI creation)
- ✅ AMO (addons.mozilla.org) and ATN (addons.thunderbird.net) publishing, chosen with `api_url_prefix`
- ✅ Skips the submission with a warning when the manifest version already exists at the store (on AMO also while it is still in review); a failed check falls back to submitting
- ✅ Reports `outcome` (`published` or `already-published`); the workflow summary shows "Already published" for a skipped submission and does not list it as a new artifact
- ✅ Timeout protection (15 minutes)

### 9. GitHub Releases (`release-github.yml`)

Creates GitHub releases with artifacts.

**Features:**
- ✅ Automatic version detection
- ✅ Configurable release tags
- ✅ Artifact attachment
- ✅ Reports `outcome` (`published`, `already-published` or `nothing-published`); the workflow summary shows "Already exists" or "Nothing published" and does not list such a run as a new artifact. `nothing-published` means the `build` artifact is missing; a failed download of an existing artifact fails the job instead
- ✅ Timeout protection (10 minutes)

The tag comes from whichever version source the repo has, checked in this order
(the same logic drives `set-git-tag.yml` and `publish-docker-image.yml`; a CI
check keeps the three copies identical, and the same check keeps the tag-name
lines of `set-git-tag.yml` and `release-github.yml` identical, so the pushed tag
and the release tag agree):

| Source | Used when |
|---|---|
| `package.json` | `tool: npm` / `yarn`, or the file is present |
| `pyproject.toml` | `tool: uv`, or the file is present |
| `Cargo.toml` | `tool: cargo`, or the file is present |
| `gradle.properties` | `tool: ./gradlew` — the `version=` line |
| `*.toc` | World of Warcraft addons — the `## Version:` field |
| `VERSION` | Anything else (Go, Bash, C, docker-only repos) |

Multi-client addons ship one `.toc` per game version, typically one per
subdirectory (`TBC/`, `Vanilla/`, `WOTLK/`), so the search is recursive with build
and dependency directories pruned. Candidates are ordered by directory depth first
and then by path, so a `.toc` at the repo root always wins over a nested one and
ties within a depth resolve deterministically. If another declares a different
version the run warns rather than silently picking one, since that is a repo bug.

The git tag and the release are named `<tag_prefix>v<version>`; `tag_prefix` is
empty by default. It is meant for repositories that call the orchestrator once per
component, so that each component gets its own tags: `tag_prefix: server-` gives
`server-v1.5.0`. Allowed characters are `A-Z a-z 0-9 . _ / -` (ASCII only), the prefix must not
start with `-`, and the resulting tag must be a valid git tag name, otherwise the
run fails. Docker image version
tags stay `v<version>`. A workflow in your repository that is triggered on tag
push has to match the prefixed tag; it starts only for a tag pushed with other
credentials than the pipeline's (see
[§5](#5-python-libraries-publish-python-librariesyml)).

One release, many assets: `artifact_path` attaches everything in the directory to
the single release, so a repo producing three client-specific ZIPs needs one
workflow, not three.

### 10. Workflow Summary (`summarize-workflow.yml`)

Aggregates and reports results from all publishing workflows.

**Features:**
- ✅ Comprehensive status tracking across all workflows
- ✅ Visual summary table with status indicators
- ✅ Published artifacts tracking and output
- ✅ Refactored from 90 lines to 30 lines (67% reduction) using helper functions
- ✅ Quick timeout (5 minutes)

### 11. Security Scan Source (`security-scan-source.yml`)

**Pre-build security layer** that scans source code and dependencies before building.

**Features:**
- ✅ **Semgrep SAST**: Fast static analysis for all languages (configurable rulesets)
- ✅ **Bandit**: Python-specific source code security analysis
- ✅ **pip-audit**: Python dependency vulnerability scanning (official PyPA tool)
- ✅ **npm/yarn audit**: Node.js dependency vulnerability scanning
- ✅ **SARIF uploads**: Results appear in GitHub Security tab
- ✅ **Fail-fast**: Prevents building vulnerable code
- ✅ Timeout protection (15 minutes)

**Configuration:**
```yaml
with:
  semgrep_rules: "auto"              # auto, p/security-audit, p/owasp-top-ten, p/ci
  open_failure_issue: false          # default: true
```

**Scan failure issue (`open_failure_issue`, default `true`):** on `schedule` and `workflow_dispatch` runs, when the scan job fails, the `failure_issue` job opens one issue in the calling repository. It names each scanner step that failed: the semgrep rules (unsuppressed findings, with counts), or that no valid SARIF was produced; the vulnerable npm or yarn packages with their severity at or above `npm_audit_severity_threshold`; bandit and pip-audit by name, with a pointer to the run log. Scanners that apply to the `tool` but were skipped because an earlier scanner step failed (for example `npm audit` after a failed semgrep check) are listed under "Not run", since their findings are unknown. Lists are capped at 50 entries. There is one issue per `root_dir`, marked by a comment on the first line of its body. While it is open, later failing runs rewrite its body and add a comment only when the set of failing tools or findings changed. A later scheduled or manual run that passes comments with its run link and closes the issue. When `scheduled-audit-fix` opened an `npm audit fix` PR, the issue links it. The job does not run for push or pull request events, and it is not exposed through `build-test-publish.yml`: callers of the orchestrator get the job on `schedule` and `workflow_dispatch` runs, and opting out means calling `security-scan-source.yml` directly with `open_failure_issue: false`. The artifacts of `security-scan-source.yml` carry a suffix made from `root_dir` (sanitised slug plus a short hash), so several calls with different `root_dir` values in one workflow run do not collide and `failure_issue` downloads the summary of its own call. Calls that share a `root_dir` still use identical artifact names (and share one issue).

**Requires `issues: write`:** the job declares it, so every caller of `security-scan-source.yml` (directly or through `build-test-publish.yml`) has to grant `issues: write` whatever `open_failure_issue` is set to; without it the run fails at startup.

**All tools are 100% free and open source:**
- ✅ No signup required, no usage limits
- ✅ Industry-standard tools used by major projects
- ✅ Active maintenance and community support

### 12. Security Scan Artifacts (`security-scan-artifacts.yml`)

**Pre-publish security layer** that scans build artifacts before publishing.

**Features:**
- ✅ **Trivy**: Comprehensive filesystem scanner for packages and dependencies
- ✅ **Grype**: Alternative vulnerability scanner for redundancy
- ✅ **Filesystem scanning**: Scans artifacts from `artifact_path`. The filesystem scans are skipped when the `build` artifact is missing; a failed download of an existing artifact fails the job instead
- ✅ **Docker scan**: With `docker_meta`, runs `docker_pre` (see [§3](#3-docker-publishing-publish-docker-imageyml)), then builds each image for `linux/amd64` and scans it with Trivy. As in the publish job, the Docker scan is skipped when `artifact_path` is set and the `build` artifact is missing; a failed download of an existing artifact fails the scan instead. A `docker_meta` that is not a non-empty JSON array fails the scan
- ✅ **Security summary tables**: Visual vulnerability reports in workflow output
- ✅ **Security gate**: Blocks publishing of vulnerable artifacts
- ✅ Timeout protection (20 minutes)

### 13. Post-Publish Verification (`post-publish-verification.yml`)

**Post-publish security layer** that verifies published Docker images.

**Features:**
- ✅ **Trivy**: Scans published Docker images pulled from registry
- ✅ **GHCR Authentication**: Logs in with the workflow's `GITHUB_TOKEN` (`github.token`)
- ✅ **Supply chain verification**: Detects post-build tampering or vulnerabilities
- ✅ **Input check**: a `docker_meta` that is set but is not a non-empty JSON array of objects with a `name` fails the verification
- ✅ **Multi-image support**: Scans all published Docker images
- ✅ **SARIF uploads**: Results appear in GitHub Security tab
- ✅ **Skipped without a push**: `build-test-publish.yml` skips the verification when the Docker job published nothing (`outcome` is `nothing-published`), and the summary shows "Skipped"
- ✅ Timeout protection (20 minutes)

**Configuration:**
```yaml
with:
  trivy_severity: "MEDIUM,HIGH,CRITICAL"  # Severity threshold
  trivy_exit_code: 1                     # 0=warn only, 1=fail build
```

**Defense-in-depth architecture:**
1. **Pre-build** (security-scan-source.yml): Scan code & dependencies → Prevent vulnerable builds
2. **Build** (test-and-build.yml): Create artifacts
3. **Pre-publish** (security-scan-artifacts.yml): Scan filesystem artifacts → Block vulnerable publishes
4. **Publish**: Docker images, npm packages, crates, etc. (the PyPI upload is parked)
5. **Post-publish** (post-publish-verification.yml): Verify published Docker images → Detect supply chain attacks ✅

### 14. npm Audit Auto-Fix (`npm-audit-autofix.yml`)

**Automatic remediation** when `npm audit` fails: the workflow runs `npm audit fix` and opens a pull request with the changes. `security-scan-source.yml` calls it in one of two modes:

| | `branch` | `scheduled` |
|---|---|---|
| Trigger | a pull request from any branch of the same repository (Dependabot and feature branches) | `schedule` or `workflow_dispatch` |
| PR base | the triggering branch | the default branch, or `audit_fix_base_branch` |
| Fix branch | `audit-fix/<branch>-<sha>` (without a leading `dependabot/`) | `audit-fix/scheduled` (reused) |
| Existing PR | a new one per push | updated in place, the branch is force-pushed |

For a `root_dir` other than `.`, the fix branch ends in a suffix made from it (a slug and a short hash) and the PR title names it, so several calls with different `root_dir` values do not share a branch.

**Flow:**
```
branch:    PR → npm audit fails → fix PR against the PR's branch →
           human merges it → the fix reaches that PR's base branch with it

scheduled: scheduled or manual run → npm audit fails → fix PR against the base →
           human merges it
```

**Features:**
- ✅ Runs `npm audit fix` without `--force`: findings that need a major update stay open
- ✅ Fails the job when `npm audit fix` itself fails (for example when the registry is unreachable) and no package changed, instead of reporting findings without a fix. Only a changed or removed package leads to a pull request, not a lockfile that npm merely rewrote (`lockfileVersion` 1)
- ✅ Opens a PR with a summary table
- ✅ Verifies whether the audit is clean after the fix; when that audit itself fails, the pull request reports the result as not verified
- ✅ The check after the fix follows `omit_dev` like the calling security scan; `npm audit fix` runs without `--omit=dev` and covers dev dependencies as well
- ✅ Only modifies `package-lock.json`, never `package.json`
- ✅ Timeout protection (15 minutes)

**Skipped:** pull requests from forks, and pull requests whose own branch starts with `audit-fix/`.

**Configuration:** both inputs belong to `security-scan-source.yml`; `build-test-publish.yml` does not expose them.
```yaml
enable_npm_audit_autofix: true  # turns both modes on or off (default: true)
audit_fix_base_branch: ""       # base of scheduled fix PRs (default: the default branch)
```

A direct caller of `security-scan-source.yml` passes `head_ref: ${{ github.head_ref }}` for the `branch` mode; `build-test-publish.yml` fills it in itself.

**Required repository setting:** Go to **Settings → Actions → General → Workflow permissions** and enable **"Allow GitHub Actions to create and approve pull requests"**. Without this, the workflow cannot open the fix PR.

## 🔧 Setup Instructions

### 1. Required Secrets & Permissions

#### Required Permissions (ALL WORKFLOWS)

**IMPORTANT:** The `id-token: write` permission is **REQUIRED for all workflows**, regardless of which publishing targets you use:

```yaml
jobs:
  build_and_deploy:
    uses: tehw0lf/workflows/.github/workflows/build-test-publish.yml@main
    permissions:
      id-token: write       # REQUIRED - Always needed for OIDC (npm/crates.io Trusted Publishing, SBOM attestation + future integrations)
      attestations: write   # Required by the build job (SBOM provenance attestation)
      actions: write        # Required for workflow management
      contents: write       # Required for GitHub releases
      packages: write       # Required for Docker/GHCR publishing
      security-events: write # REQUIRED - For security scanning SARIF uploads
      issues: write         # Required (scan failure issue of security-scan-source.yml)
      pull-requests: write  # Required (npm audit auto-fix job of security-scan-source.yml)
    with:
      tool: npm
      # ... other inputs
```

**Why are these permissions always required?**

**`id-token: write`:**
- Currently used for npm and Rust Trusted Publishing (no NPM_TOKEN or CARGO_REGISTRY_TOKEN needed!); PyPI publishing is parked
- Currently used for the SBOM attestation of npm/yarn builds (`attest_sbom` job of `test-and-build.yml`)
- Planned for future OIDC integrations with other publishing targets (Docker registries, etc.)
- Due to GitHub Actions limitations, permissions cannot be conditionally granted in reusable workflows
- Must be set at the top-level calling workflow, even if you're not publishing to npm or crates.io

**`attestations: write`:**
- Required by the `attest_sbom` job, which attests SBOM provenance with Sigstore.
  It runs separately from `test_and_build`, so the OIDC token never shares a job
  with `npm ci` or the project's scripts
- Only takes effect for `tool: npm` / `tool: yarn` with an `artifact_path`, but
  must be granted regardless — permissions are evaluated before the job runs and
  cannot be made conditional
- Omitting it fails the run at startup whatever `tool` is set to: a caller that
  grants less than a called job declares is rejected before any job starts, even
  when the job's `if` would skip it
- Pull requests from forks are not attested: GitHub gives them no OIDC token,
  so `attest_sbom` is skipped there

**`security-events: write`:**
- Required for uploading SARIF reports to GitHub Security tab
- Enables centralized security vulnerability tracking across repositories
- Provides detailed security findings for Semgrep, Bandit, Trivy, and Grype scans
- Cannot be conditionally granted in reusable workflows

**`issues: write`:**
- Required by the `failure_issue` job of `security-scan-source.yml`, which opens, updates and closes the scan failure issue (`open_failure_issue`)
- Needed whatever `open_failure_issue` is set to: permissions are evaluated before the job's `if`, and a caller that grants less than a called job declares fails at startup
- Cannot be conditionally granted in reusable workflows

**`pull-requests: write`:**
- Required by the `audit_fix` job of `npm-audit-autofix.yml`, called by `security-scan-source.yml`, to open the fix pull request
- Needed whatever `enable_npm_audit_autofix` or `tool` is set to: a caller that grants less than a called job declares fails at startup, even when the job's `if` would skip it

#### Required Secrets

Add these secrets to your repository settings based on your publishing targets:

```yaml
# For Docker publishing
GITHUB_TOKEN: # Auto-provided by GitHub

# For npm publishing - NO NPM_TOKEN NEEDED!
# Uses Trusted Publishing (Provenance) with OIDC
# Requires: id-token: write permission (see above)

# For Python publishing - NO UV_TOKEN NEEDED!
# Upload step is currently parked (see §5); the job only checks the build artifact
# Requires: id-token: write permission (see above)

# For Rust/Cargo publishing - NO CARGO_REGISTRY_TOKEN NEEDED!
# Uses OIDC Trusted Publishing (RFC 3691)
# Requires: id-token: write permission (see above)

# For Firefox extensions
ADDON_API_KEY: # AMO or ATN API key, matching addon_api_url_prefix
ADDON_API_SECRET: # AMO or ATN API secret, matching addon_api_url_prefix

# For Nx Cloud (optional)
NX_CLOUD_ACCESS_TOKEN: # Nx Cloud access token
```

### 2. Release-it Configuration for npm Publishing

When using `release-it` with Trusted Publishing, you need to configure it to skip npm's built-in checks since the workflow handles authentication via OIDC.

Create a `.release-it.json` file in your project root:

```json
{
  "npm": {
    "skipChecks": true
  }
}
```

**Why is this needed?**
- Release-it normally checks for npm authentication before publishing
- With Trusted Publishing, authentication happens automatically via GitHub's OIDC token
- `skipChecks: true` tells release-it to trust the workflow's authentication

### 3. Project Structure Examples

#### Node.js Project with npm Publishing
```
project/
├── package.json
├── .release-it.json     # Required for release-it + Trusted Publishing
├── src/
├── dist/
├── Dockerfile (optional)
└── .github/workflows/ci.yml
```

#### Node.js Project (without release-it)
```
project/
├── package.json
├── src/
├── dist/
├── Dockerfile (optional)
└── .github/workflows/ci.yml
```

#### Python Project
```
project/
├── pyproject.toml
├── uv.lock
├── src/
├── dist/
└── .github/workflows/ci.yml
```

#### Rust Project
```
project/
├── Cargo.toml
├── Cargo.lock
├── src/
│   ├── main.rs (binary)
│   └── lib.rs (library)
├── tests/
├── benches/
├── target/
└── .github/workflows/ci-cd.yml
```

#### Monorepo with Libraries
```
project/
├── package.json
├── packages/
│   ├── lib1/package.json
│   └── lib2/package.json
├── apps/
└── nx.json
```

## 🛡️ Security Features

#### NPM SBOM Attestation
The npm publishing workflow generates and attests Software Bill of Materials (SBOM) for supply chain security:
- **Automatic SBOM generation**: Creates SBOM from package-lock.json/yarn.lock using CycloneDX
- **Sigstore attestation**: Signs SBOM with keyless signing via GitHub's OIDC (eliminates need for signing keys)
- **Format**: CycloneDX (`sbom/sbom.cyclonedx.json`)
- **Artifact retention**: SBOM uploaded as workflow artifact with 90-day retention
- **Verification**: Consumers can verify attestations using `npm audit signatures`

**Configuration:** SBOM attestation is controlled by `enable_sbom_attestation`, an
input of `test-and-build.yml` (default: `true`). It is **not exposed by the
`build-test-publish.yml` orchestrator** — callers using the orchestrator get the
default and cannot turn it off; to configure it, call `test-and-build.yml`
directly. It only takes effect for `tool: npm` or `tool: yarn`.

The SBOM is generated in **CycloneDX** format (`sbom/sbom.cyclonedx.json`). There
is no `sbom_format` input.

**Verifying SBOM attestations as a consumer:**
```bash
# Download attestation bundle for a published package
npm audit signatures <package-name>

# View SBOM details
gh attestation verify oci://registry.npmjs.org/<namespace>/<package>@<version> \
  --owner <github-org>
```

**Benefits:**
- ✅ Supply chain transparency: Full visibility into all dependencies
- ✅ Vulnerability tracking: Quick querying against known malicious packages
- ✅ Compliance: Meet SLSA/SSDF regulatory requirements
- ✅ Incident response: Rapid impact analysis during supply chain attacks

### Triple-Layer Security Scanning (Defense-in-Depth)

**100% free and open-source security tools** - no signup, no limits, industry-standard:

#### Layer 1: Pre-Build Source Scanning
Prevents vulnerable code from being built:
- ✅ **Semgrep SAST**: Fast static analysis for all languages
  - Configurable rulesets: auto, p/security-audit, p/owasp-top-ten, p/ci
  - Detects: SQL injection, XSS, hardcoded secrets, insecure patterns
- ✅ **Bandit** (Python): Source code security analysis for Python projects
- ✅ **pip-audit** (Python): Official PyPA tool for dependency vulnerability scanning
- ✅ **npm/yarn audit** (Node.js): Built-in dependency vulnerability scanning

#### Layer 2: Pre-Publish Artifact Scanning
Security gate before publishing:
- ✅ **Trivy**: Comprehensive filesystem vulnerability scanner
  - Scans: Filesystem artifacts, packages, dependencies
  - Configurable severity thresholds (UNKNOWN, LOW, MEDIUM, HIGH, CRITICAL)
- ✅ **Grype**: Redundant vulnerability scanner for additional coverage
- ✅ **Security summary tables**: Visual reports in workflow output
- ✅ **SARIF uploads**: Centralized findings in GitHub Security tab

#### Layer 3: Post-Publish Verification
Verifies published Docker images:
- ✅ **Trivy**: Scans published Docker images from registry
  - Logs in to GHCR with the workflow's `GITHUB_TOKEN` (`github.token`)
  - Pulls and scans actual deployed images
  - Detects post-build supply chain attacks
- ✅ **SARIF uploads**: Results appear in GitHub Security tab
- ✅ **Multi-image support**: Scans all published Docker images
- ✅ **Skipped without a push**: not run by `build-test-publish.yml` when the Docker job published nothing

#### Configuration
```yaml
with:
  semgrep_rules: "auto"                      # Semgrep ruleset
  trivy_severity: "MEDIUM,HIGH,CRITICAL"     # Severity threshold
  trivy_exit_code: 1                        # 0=warn only, 1=fail build
```

#### Execution Flow
```
lint → security_scan_source → test_and_build → security_scan_artifacts → set_git_tag → [publishing jobs] → post_publish_verification
  ✅         ✅                      ✅                   ✅                  ✅                ✅                       ✅
```

All jobs depend on successful security scans - **vulnerable code cannot be published** and **published images are verified**.

### Enhanced Security

- ✅ Actions pinned to commit SHAs, checked weekly by Dependabot
- ✅ Minimal permissions (contents: read by default)
- ✅ Early secret validation with categorized exit codes
- ✅ Defense-in-depth security architecture

### Input Validation

- ✅ JSON validation for Docker metadata
- ✅ Library name sanitization
- ✅ Path traversal prevention

### Access Control

- ✅ Minimal required permissions
- ✅ Secret-based conditional execution
- ✅ Artifact existence validation

### Timeouts

- ✅ Timeouts per job (5-180 minutes; in `security-scan-dast.yml` the limit depends on `scan_type`); the optional CodeQL job of `security-scan-source.yml` sets none
- ✅ Prevents runaway builds
- ✅ Resource usage optimization

## 🚀 Performance Optimizations

### Enhanced Performance
- ✅ Optimized timeouts for faster feedback
- ✅ Conditional Playwright setup (only when needed)
- ✅ Comprehensive workflow summary with status reporting
- ✅ Refactored summary workflow (67% code reduction)

### Caching Strategy
- ✅ Multi-language dependency caching
- ✅ Build tool caches (npm, pip, gradle, maven)
- ✅ Cross-platform cache keys
- ✅ Tool-specific cache keys for optimal isolation

### Conditional Execution
- ✅ Publishing on `push` events only, on any branch
- ✅ Artifact-dependent publishing
- ✅ Tool-specific optimizations

### Automated Maintenance
- ✅ Dependabot configuration for weekly GitHub Actions updates
- ✅ Automated security patch application
- ✅ Reduced manual maintenance burden

## 📊 Usage Examples

### Simple Node.js App (with npm Publishing)
```yaml
name: build and publish pipeline

on:
  push:
    branches:
      - main
  pull_request:

jobs:
  build:
    name: external workflow
    uses: tehw0lf/workflows/.github/workflows/build-test-publish.yml@main
    permissions:
      id-token: write       # REQUIRED - Always needed (npm Trusted Publishing, SBOM attestation + future OIDC)
      attestations: write   # Required for SBOM provenance attestation (npm/yarn builds)
      actions: write        # Required for workflow management
      contents: write       # Required for GitHub releases
      packages: write       # Required for Docker/GHCR publishing
      security-events: write # Required for security scanning (SARIF uploads)
      issues: write         # Required (scan failure issue of security-scan-source.yml)
      pull-requests: write  # Required (npm audit auto-fix job of security-scan-source.yml)
    with:
      tool: npm
      lint: "run lint"
      test: "run test"
      build_branch: "run build" # builds on pull requests
      build_main: "run build"
      artifact_path: "dist"
      library_path: "dist"
```

### Docker + npm Publishing
```yaml
uses: tehw0lf/workflows/.github/workflows/build-test-publish.yml@main
permissions:
  id-token: write       # REQUIRED - Always needed (npm Trusted Publishing, SBOM attestation + future OIDC)
  attestations: write   # Required for SBOM provenance attestation (npm/yarn builds)
  contents: write       # Required for GitHub releases and git tags
  packages: write       # Required for Docker publishing to GHCR
  security-events: write # Required for security scanning (SARIF uploads)
  issues: write         # Required (scan failure issue of security-scan-source.yml)
  actions: write        # Required for workflow management
  pull-requests: write  # Required (npm audit auto-fix job of security-scan-source.yml)
with:
  tool: npm
  build_main: "run build"
  artifact_path: "dist"
  library_path: "dist"
  docker_meta: '[{"name":"my-app","file":"Dockerfile"}]'
  docker_namespace: "mycompany"
  registry: "ghcr.io"
```

### Python Package
```yaml
uses: tehw0lf/workflows/.github/workflows/build-test-publish.yml@main
permissions:
  id-token: write       # REQUIRED - Always needed (PyPI upload is parked)
  attestations: write   # Required by the build job (SBOM provenance attestation)
  contents: write       # Required for GitHub releases and git tags
  security-events: write # Required for security scanning (SARIF uploads)
  issues: write         # Required (scan failure issue of security-scan-source.yml)
  actions: write        # Required for workflow management
  packages: write       # Required for Docker/GHCR publishing
  pull-requests: write  # Required (npm audit auto-fix job of security-scan-source.yml)
with:
  tool: uv
  install: "sync"
  lint: "run lint"
  test: "run test"
  build_main: "build"
  artifact_path: "dist"
  publish_python_libraries: true
```

### Rust Crate
```yaml
name: CI/CD

on:
  push:
    branches:
      - main
  pull_request:

jobs:
  build_and_publish:
    uses: tehw0lf/workflows/.github/workflows/build-test-publish.yml@main
    permissions:
      id-token: write       # REQUIRED - For OIDC Trusted Publishing to crates.io
      attestations: write   # Required by the build job (SBOM provenance attestation)
      actions: write
      contents: write
      packages: write
      security-events: write
      issues: write         # Required (scan failure issue of security-scan-source.yml)
      pull-requests: write  # Required (npm audit auto-fix job of security-scan-source.yml)
    with:
      tool: cargo
      build_branch: "build --release" # builds on pull requests
      build_main: "build --release"
      artifact_path: target/release/my-crate

      # Rust configuration (all optional - defaults shown)
      rust_version: stable
      enable_rustfmt: true
      enable_clippy: true
      clippy_args: "-- -D warnings"


      # GitHub release configuration (optional)
      publish_github_release: true
```

**Note:** Before first publish, configure Trusted Publisher on crates.io for your repository. No secrets required!

### Bash Scripts
```yaml
uses: tehw0lf/workflows/.github/workflows/build-test-publish.yml@main
permissions:
  id-token: write       # REQUIRED - Always needed
  attestations: write   # Required for SBOM provenance attestation (npm/yarn builds)
  contents: write       # Required for GitHub releases and git tags
  security-events: write # Required for security scanning (SARIF uploads)
  issues: write         # Required (scan failure issue of security-scan-source.yml)
  actions: write        # Required for workflow management
  packages: write       # Required for Docker/GHCR publishing
  pull-requests: write  # Required (npm audit auto-fix job of security-scan-source.yml)
with:
  tool: bash
  install: "install.sh"
  lint: "lint.sh"
  test: "test.sh"
  build_main: "build.sh"
  artifact_path: "dist"
```

### Lua Project

`enable_lua` only provisions the interpreter; it does not affect how scripts are
dispatched. That is `tool`'s job, and `tool` is prefixed onto every script
command. A pure Lua project therefore uses `tool: bash`, because its suite is
driven from a runner script rather than `lua <script> <args>` — but any other
`tool` works too when a build merely needs Lua available (a `cargo` build script,
for instance).

The interpreter is built from source by `leafo/gh-actions-lua` and cached per
version, so pin the exact version your target runtime uses — for example a World
of Warcraft 3.3.5a addon runs Lua 5.1, so testing against 5.4 would accept syntax
the game rejects.

```yaml
uses: tehw0lf/workflows/.github/workflows/build-test-publish.yml@main
permissions:
  id-token: write       # REQUIRED - Always needed
  contents: write       # Required for GitHub releases
  security-events: write # Required for security scanning (SARIF uploads)
  issues: write         # Required (scan failure issue of security-scan-source.yml)
  attestations: write   # Required by the build job (SBOM provenance attestation)
  actions: write        # Required for workflow management
  packages: write       # Required for Docker/GHCR publishing
  pull-requests: write  # Required (npm audit auto-fix job of security-scan-source.yml)
with:
  tool: bash
  enable_lua: true
  lua_version: "5.1.5"
  test: "./test/run.sh"
  build_main: "./build.sh"
  artifact_path: "dist"
  publish_github_release: true
```

The action installs into `.lua/bin` and puts it on `PATH`, so scripts call `lua`
directly. It does **not** create version-suffixed names such as `lua5.1`, so a
runner script that hardcodes those will pass locally against a distro package and
then fail in CI. Have the script probe for both names, and do not assume `luac`
is present — the action documents `lua` on `PATH` but says nothing about `luac`.

## 🔄 Workflow Dependencies

```mermaid
graph TD
    A[build-test-publish.yml] --> L[lint.yml]
    A --> M[security-scan-source.yml]
    A --> B[test-and-build.yml]
    A --> N[security-scan-artifacts.yml]
    A --> G[set-git-tag.yml]
    A --> C[publish-docker-image.yml]
    A --> D[publish-npm-libraries.yml]
    A --> E[publish-python-libraries.yml]
    A --> F[publish-firefox-extension.yml]
    A --> H[release-github.yml]
    A --> K[publish-crates-io.yml]
    A --> P[publish-maven-central.yml]
    A --> O[post-publish-verification.yml]
    A --> J[summarize-workflow.yml]

    L --> M
    M --> B
    B --> N
    N --> G
    G --> C
    G --> D
    G --> E
    G --> F
    G --> H
    G --> K
    G --> P
    C --> O
    O --> J
    D --> J
    E --> J
    F --> J
    H --> J
    K --> J
    P --> J
    M --> R[npm-audit-autofix.yml]

    C --> I[External: check-artifact + download-artifact]
    D --> I
    E --> Q[External: check-artifact]
    H --> I
    K --> I
    N --> I
    B --> S[External: download-artifact]
    M --> S
```

**Execution order:**
1. **lint** - Validate all workflows with actionlint
2. **security-scan-source** - Pre-build security scanning (Semgrep, Bandit, pip-audit, npm audit)
3. **test-and-build** - Run tests and build artifacts
4. **security-scan-artifacts** - Pre-publish security scanning (Trivy, Grype on filesystem artifacts)
5. **set-git-tag** - Set the version tag (push only); a failure stops all publishing jobs
6. **[publishing jobs]** - Only execute if all security scans and the tag job pass
7. **post-publish-verification** - Verify published Docker images from registry
8. **summarize-workflow** - Aggregate results and report status

## 🆘 Troubleshooting

### Common Issues

1. **Build timeouts**: the test and build job is limited to 180 minutes in `test-and-build.yml` and no input changes that; a build that exceeds it has to get faster, or the limit has to be changed in this repository
2. **Cache misses**: Check cache key patterns and dependencies
3. **Permission errors**: Verify repository secrets and permissions
4. **Artifact not found**: Ensure `artifact_path` is correctly set

### npm Trusted Publishing Issues

#### Error: "npm ERR! need auth This command requires you to be logged in"
**Solution:** Ensure `id-token: write` permission is set in your workflow. Grant the whole block from [Required Permissions (ALL WORKFLOWS)](#required-permissions-all-workflows), which includes `id-token: write`: scopes left out of a `permissions` block are set to `none`.

#### Error: "release-it: npm authentication check failed"
**Solution:** Add `.release-it.json` to skip npm checks when using Trusted Publishing:
```json
{
  "npm": {
    "skipChecks": true
  }
}
```

#### Error: "Unable to get OIDC token"
**Solution:**
- Verify `id-token: write` permission is granted
- Ensure your npm package is configured for [Trusted Publishing on npmjs.com](https://docs.npmjs.com/generating-provenance-statements)
- Check that your GitHub repository has access to npm's OIDC provider

### Security Scanning Issues

#### Error: "failed to upload SARIF"
**Solution:** Ensure `security-events: write` permission is granted. Grant the whole block from [Required Permissions (ALL WORKFLOWS)](#required-permissions-all-workflows), which includes `security-events: write`: scopes left out of a `permissions` block are set to `none`.

#### Error: "Semgrep scan failed"
**Solution:**
- Check the security tab for specific findings
- Review Semgrep rules configuration (`semgrep_rules` input)
- For false positives, add `# nosemgrep` comments or adjust ruleset

#### Error: "Trivy found HIGH vulnerabilities"
**Solution:**
- Review vulnerabilities in the security tab or workflow output
- Update dependencies to patched versions
- Adjust severity threshold if needed: `trivy_severity: "CRITICAL"` (less strict)
- Set `trivy_exit_code: 0` to warn only (not recommended for production)

### Debug Mode

Enable debug logging by adding this secret:
```yaml
ACTIONS_STEP_DEBUG: true
```

## 📝 Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test with a sample project
5. Submit a pull request

## 📄 License

This workflow collection is available under the MIT License. See [LICENSE](LICENSE) for the full text.
