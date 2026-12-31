# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

This is a collection of reusable GitHub Actions workflows designed to provide comprehensive CI/CD automation for multiple languages and platforms. The workflows support Node.js, Python, Rust, Go, Java, Gradle, Maven, Lua, and Bash projects with automated testing, building, and publishing to various registries (Docker, npm, PyPI (upload parked), crates.io, Maven Central, Firefox and Thunderbird add-ons).

## Architecture

### Core Workflow Pattern
The repository follows a hierarchical workflow structure:

1. **Universal Orchestrator** (`build-test-publish.yml`): Main entry point that orchestrates all other workflows based on inputs
2. **Core Build Workflow** (`test-and-build.yml`): Handles testing, building, and artifact creation
3. **Publishing Workflows**: Specialized workflows for different publication targets
4. **Third-party Actions**: External actions for artifact existence checking and downloading

### Workflow Dependencies
```
build-test-publish.yml (orchestrator)
├── lint.yml (validates workflows)
├── security-scan-source.yml (pre-build security scanning)
├── test-and-build.yml (always runs)
├── security-scan-artifacts.yml (post-build filesystem/artifact scanning)
├── set-git-tag.yml (runs on push only)
├── publish-docker-image.yml (conditional)
├── publish-npm-libraries.yml (conditional)
├── publish-python-libraries.yml (conditional)
├── publish-crates-io.yml (conditional)
├── publish-maven-central.yml (conditional)
├── publish-firefox-extension.yml (conditional)
├── release-github.yml (conditional)
├── post-publish-verification.yml (verifies published Docker images)
└── summarize-workflow.yml (always runs after all jobs)
```

## Key Workflows

### Universal Workflow (`build-test-publish.yml`)
The main orchestrator that:
- Takes comprehensive inputs for all supported tools and platforms
- Conditionally triggers publishing workflows based on `github.event_name` (push vs pull_request) and input parameters
- Supports multi-tool builds (npm, yarn, uv, cargo, go, ./gradlew, mvn, bash)

### Test and Build (`test-and-build.yml`)
Core workflow that:
- Sets up language-specific environments (Node.js from the `node-version` pin in the workflow, Python via pyproject.toml, Java via the `java_version` input, default 25; Go from `go.mod` or `go_version`; Rust from the `rust_version` input, default `stable`; Lua via `enable_lua` / `lua_version`)
- Implements comprehensive caching for dependencies across all tools (tool-specific cache keys)
- Supports Nx monorepos with SHA optimization
- Handles Playwright E2E testing automatically (supports .ts, .js, and .mjs config variants)
- Uploads the build output as the artifact `build` for downstream workflows when `artifact_path` is set (see Artifact Management)

### Publishing Workflows
Each specialized for different targets:
- **Docker**: Multi-platform builds (amd64/arm64), registry flexibility, fail-fast: false for matrix builds; the job reports `outcome` (`published` or `nothing-published`), and the summary shows "Nothing published" without listing a new artifact
- **npm**: Version comparison, multi-library support, input sanitization, dry-run validation, **uses OIDC Trusted Publishing (no NPM_TOKEN required)**, **SBOM generation and attestation with Sigstore**; the job reports `outcome` (`published`, `already-published` or `nothing-published`), and the summary shows "Already published" or "Nothing published" without listing a new artifact
- **Python**: artifact validation only, after `set-git-tag.yml`, which sets the version tag; the direct `uv publish` step is **parked** (PyPI Trusted Publishing does not work through a reusable workflow) — publish from a workflow in the calling repo triggered by `workflow_run` (completed, default branch, successful `push` run); a tag-push trigger only works when the tag is pushed with other credentials than the pipeline's, which uses the default `GITHUB_TOKEN`
- **crates.io**: `cargo publish` for `tool: cargo` with **OIDC Trusted Publishing (no CARGO_REGISTRY_TOKEN secret required)**; a version that crates.io already has is skipped, and an API answer other than 200 or 404 fails the job; `cargo_dry_run` runs `cargo publish --dry-run` instead of the upload; the job reports `outcome` (`published`, `already-published` or `dry-run`), and the summary shows "Already published" or "Dry run" without listing a new artifact
- **Maven Central**: Gradle only (`tool: ./gradlew` with the `com.vanniktech.maven.publish` plugin), on with `publish_maven_central: true`; needs the `MAVEN_CENTRAL_USERNAME`, `MAVEN_CENTRAL_PASSWORD`, `GPG_PRIVATE_KEY` and `GPG_PASSPHRASE` secrets (no OIDC); reads the coordinates from the generated POM, rejects snapshots and a version that differs from the one `gradle.properties` declares, and skips the upload of a version that is already published; `maven_central_dry_run` signs and publishes to Maven Local only; the job reports `outcome` (`published`, `already-published` or `dry-run`)
- **Firefox/Thunderbird**: XPI packaging, publishing to AMO or ATN via `addon_api_url_prefix`; `addon_approval_timeout` defaults to `0` because AMO never auto-signs listed add-ons, so there is no signed XPI to wait for; a check before signing skips the submission with a warning when the store already has the manifest version (HTTP 200 from the version endpoint, on AMO also while in review; on ATN the response must also list files), and any other result (404, other status, network error, missing credentials, a crash of the check) submits as before; the job reports `outcome` (`published` or `already-published`) and the summary shows "Already published" without listing a new artifact for a skipped submission
- **GitHub**: Release creation with artifact attachment; the release `Release <tag_prefix>vX.Y.Z` is created on the tag `<tag_prefix>vX.Y.Z` from the manifest version (see GitHub Release Versioning), and an existing release is skipped; the job reports `outcome` (`published`, `already-published` or `nothing-published`), and the summary shows "Already exists" or "Nothing published" without listing a new artifact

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

### Security Scanning Workflows
**Triple-layer defense-in-depth security approach** with 100% free, open-source tools:

#### Layer 1: Pre-Build Security Scan (`security-scan-source.yml`)
Scans source code and dependencies **before building**:
- **Semgrep**: Fast SAST for all languages (configurable rulesets)
- **Bandit**: Python-specific source code security analysis
- **pip-audit**: Python dependency vulnerability scanning (official PyPA tool)
- **npm audit** / **yarn audit**: Node.js dependency vulnerability scanning
- Uploads SARIF reports to GitHub Security tab
- Fails fast to prevent building vulnerable code

##### Scan failure issue (`open_failure_issue`)
The `failure_issue` job of `security-scan-source.yml` opens one issue per
`root_dir` in the calling repository when a `schedule` / `workflow_dispatch`
scan fails, updates it while it keeps failing (a comment only when the set of
failing tools or findings changed) and closes it when a later scheduled/manual
run passes. It is on by default; `open_failure_issue: false` opts out. It is
not exposed by `build-test-publish.yml`, so callers of the orchestrator get it
on `schedule` / `workflow_dispatch` runs and can opt out only by calling
`security-scan-source.yml` directly with `open_failure_issue: false`. The
artifacts of `security-scan-source.yml` carry a suffix made from `root_dir`
(sanitised slug plus a short hash), so several calls with different `root_dir` values in one run do not collide
and `failure_issue` downloads the summary of its own call. Calls that share a
`root_dir` still use identical names (tracked in #216). Its job declares `issues: write`, so every
caller of `security-scan-source.yml` and `build-test-publish.yml` must grant
that permission whatever the input says. The scripts read scanner output in the
`scan_source` step `summarize scan failures`; values reach them through `env:`.
Scanners that apply to the `tool` but were skipped after an earlier scanner step
failed are listed under "Not run" in the summary.

##### npm audit auto-fix (`npm-audit-autofix.yml`)
When `npm audit` fails, this workflow runs `npm audit fix` and opens a PR with the
resulting `package-lock.json` changes. It has two modes, both dispatched
automatically from `security-scan-source.yml`:

| | `branch` | `scheduled` |
|---|---|---|
| Trigger | any PR branch in this repo (Dependabot **and** feature branches) except `audit-fix/` branches | `schedule` or `workflow_dispatch` |
| PR base | the triggering branch | default branch (or `audit_fix_base_branch`) |
| Fix branch | `audit-fix/<branch>-<sha>` (without a leading `dependabot/`; one per push) | `audit-fix/scheduled` (reused) |
| Existing PR | new PR each time | updated in place, branch is force-pushed |

For a `root_dir` other than `.`, the fix branch ends in a suffix made from it (a
slug and a short hash) and the PR title names it, so several calls with different
`root_dir` values do not share a branch.

The `branch` mode covers everyday work: push to a feature branch, `npm audit`
fails, and a fix PR is opened against *your* branch. Merge it and carry on — the
fix reaches the base branch of your own PR when that PR is merged. The PR body
adapts to whether the trigger was Dependabot or a regular branch.

The `scheduled` mode is the low-intervention path: the daily scan finds a new
advisory, fixes it, and leaves a single mergeable PR against the base branch (the
default branch, or `audit_fix_base_branch`). Because the fix branch is rebuilt
from base on every run, later runs force-push it and edit the same PR instead of
piling up duplicates.

**Fork PRs are skipped.** A `pull_request` from a fork gets a read-only
`GITHUB_TOKEN`, so the push could not succeed; the job is skipped via a
`head.repo.full_name == github.repository` guard rather than failing. Fixing
those requires `pull_request_target`, which runs untrusted PR code with write
permissions — deliberately not done here.

Both modes run `npm audit fix` **without** `--force`, so only semver-compatible
updates are applied and `package.json` is never touched. Findings that need a
major upgrade stay open and are called out in the PR body.

**Configuration:**
```yaml
inputs:
  enable_npm_audit_autofix: true  # Enable/disable both modes (default: enabled)
  audit_fix_base_branch: ""       # Base for scheduled PRs (default: repo default branch)
```

Every caller of `security-scan-source.yml` or `build-test-publish.yml` must grant
`contents: write` and `pull-requests: write`, also with
`enable_npm_audit_autofix: false`: the auto-fix job declares them to push the
branch and open the PR, and a caller that grants less fails at startup.

#### Layer 2: Post-Build Artifact Scan (`security-scan-artifacts.yml`)
Scans **build artifacts** before publishing:
- **Trivy**: Comprehensive filesystem scanner for packages and dependencies
- **Grype**: Alternative vulnerability scanner for redundancy
- Scans filesystem artifacts from `artifact_path`; the filesystem scans are skipped when `artifact_path` is set and the `build` artifact is missing, and a failed download of an existing artifact fails the job instead
- With `docker_meta`, runs `docker_pre` in `root_dir` (on every event), then builds each image for `linux/amd64` and scans it with Trivy, so the scan and the publish job build from the same prepared files; a non-zero exit of `docker_pre` fails the scan and blocks all publish jobs, and `DOCKER_VERSION_TAG` is set in the publish job only. As in the publish job, the Docker scan is skipped when `artifact_path` is set and the `build` artifact is missing; a failed download of an existing artifact fails the scan instead. A `docker_meta` that is not a non-empty JSON array fails the scan
- Generates security summary tables in workflow output
- Acts as security gate before publishing

#### Layer 3: Post-Publish Verification (`post-publish-verification.yml`)
Verifies **published Docker images** after deployment:
- **Trivy**: Scans published Docker images pulled from registry
- Logs in to GHCR with the workflow's `GITHUB_TOKEN` (`github.token`)
- Runs after `publish_docker_image` job completes
- Scans actual published images to detect post-build supply chain attacks
- Uploads SARIF reports to GitHub Security tab
- A `docker_meta` that is set but is not a non-empty JSON array of objects with a `name` fails the verification
- Only runs when `docker_meta` is provided and publishing is enabled, and the Docker job's `outcome` is not `nothing-published`

**Configuration:**
```yaml
inputs:
  semgrep_rules: "auto"              # auto, p/security-audit, p/owasp-top-ten, p/ci
  trivy_severity: "MEDIUM,HIGH,CRITICAL"  # Severity threshold
  trivy_exit_code: 1               # 0=warn only, 1=fail build
```

**All security tools are:**
- ✅ Completely free for open source (no signup, no limits)
- ✅ Open source projects with active maintenance
- ✅ Industry-standard tools used by major projects

### Summary Workflow (`summarize-workflow.yml`)
Dedicated workflow for result aggregation that:
- Collects status from all workflows including security scans
- Generates comprehensive workflow summary with status table
- Tracks and outputs published artifacts list
- Provides visual status indicators (✅ Published, ⏭️ Skipped, 🔒 Security Passed)
- Recently refactored from 90 lines to 30 lines (67% reduction) using helper functions

## Working with This Repository

### Testing Workflow Changes
Since this repository contains reusable workflows, testing requires:
1. Create a test repository that references the workflows
2. Use the `@main` or specific branch/tag when referencing workflows
3. Test with minimal example projects for each supported tool

### Common Development Commands
This repository doesn't contain traditional build commands since it's pure GitHub Actions YAML. Instead:

```bash
# Lint workflows with actionlint (recommended)
actionlint .github/workflows/*.yml

# Test workflow locally (if using act)
act -W .github/workflows/test-and-build.yml

# Check workflow references
grep -r "uses.*/.github/workflows" .github/workflows/
```

### Workflow Validation with actionlint
The repository uses [actionlint](https://github.com/rhysd/actionlint) for static analysis of workflow files:
- **Pre-execution validation gate**: The `lint.yml` workflow is called as the first job in `build-test-publish.yml`
- **Safety mechanism**: All jobs depend on successful lint validation - invalid workflows cannot execute
- **Automated CI**: Also runs independently on every pull request, whatever files it changes, and on a push to `main` that changes `.github/workflows/**`, `.github/actionlint.yaml` or `.github/scripts/**`; a push to another branch without a pull request is not linted
- **Local validation**: Run `actionlint .github/workflows/*.yml` before committing
- **Version-source blocks**: In this repository `lint.yml` also compares the marked blocks (see GitHub Release Versioning); this step is skipped in callers
- **Expressions in `run:` scripts**: In this repository `lint.yml` also fails when a `run:` script contains `${{` (see "Expressions in `run:` scripts"); this step is skipped in callers
- **Reusable workflow support**: actionlint validates inputs/outputs/secrets in reusable workflows
- **Installation**: `bash <(curl https://raw.githubusercontent.com/rhysd/actionlint/main/scripts/download-actionlint.bash)`

#### Validation Gate Architecture
```
build-test-publish.yml execution flow:
  1. lint (validates all workflows) ← MUST PASS
      ├─ Generate hash of all workflow files
      ├─ Check cache for this hash
      ├─ If cache hit: skip validation (instant ✅)
      └─ If cache miss: run actionlint (only a run in tehw0lf/workflows with WORKFLOW_VALIDATION_TOKEN stores the hash)
  2. security_scan_source (pre-build security) ← MUST PASS
      ├─ Semgrep SAST (all languages)
      ├─ Bandit (Python source code)
      ├─ pip-audit (Python dependencies)
      └─ npm/yarn audit (Node.js dependencies)
  3. test_and_build (needs: security_scan_source) ← Only runs if security passes
  4. security_scan_artifacts (pre-publish security) ← MUST PASS
      ├─ Trivy (filesystem artifacts)
      └─ Grype (backup filesystem scanner)
  5. set_git_tag (push only, needs: security_scan_artifacts) ← MUST PASS
  6. [publishing jobs] (needs: security_scan_artifacts, set_git_tag) ← Only runs if artifacts are secure and the tag job passed
      ├─ publish_docker_image
      ├─ publish_npm_libraries
      ├─ publish_python_libraries
      ├─ publish_firefox_extension
      ├─ release_github
      ├─ publish_crates_io
      └─ publish_maven_central
  7. post_publish_verification (post-publish security) ← MUST PASS
      └─ Trivy (scans published Docker images from registry)
  8. summarize (needs: all jobs)
```

This ensures that workflows on the `main` branch are always valid and secure before execution, during publishing, and after deployment.

#### Cross-Repository Validation Caching
The lint workflow implements intelligent caching to avoid redundant validation:
- **Hash-based cache key**: Generates SHA256 hash of all workflow files
- **Cross-repository sharing**: Every repository using these workflows reads the cache (a public Gist), but only runs in `tehw0lf/workflows` with `WORKFLOW_VALIDATION_TOKEN` write it, each write replacing the stored hash. A miss in a calling repository is validated but not stored, so the next caller misses as well until such a run has written the hash
- **Automatic invalidation**: Cache key changes when any workflow file is modified
- **Performance**: While the Gist holds the hash of the current workflows, a run skips installing and running actionlint

**Example flow:**
1. A run in `tehw0lf/workflows` with the token → cache miss → validates workflows → writes hash `abc123` to the Gist
2. Repository A (caller, same workflow version) → cache hit for `abc123` → skips validation ✅
3. A pull request in `tehw0lf/workflows` changes a workflow → its run with the token writes hash `def456`, replacing `abc123` → callers, which use `main`, miss and validate without storing the result until a run writes the hash of `main` again (another pull request's run, for example) or the pull request is merged
4. The pull request is merged → callers → cache hit for `def456` → skip validation ✅. If the stored hash is not the one of `main` (another write in between, for example), callers miss until a run in `tehw0lf/workflows` with the token has written it

### Security Considerations
- All workflows implement input validation and sanitization
- Enhanced security with minimal permissions (contents: read by default)
- Early secret validation with categorized exit codes (2: missing secrets, 3: invalid input)
- Secrets are conditionally used (workflows only run when secrets exist)
- Optimized timeouts prevent runaway builds (5-180 minutes depending on the job; the optional CodeQL job of `security-scan-source.yml` sets none)
- Minimal permissions principle applied to all jobs

#### Expressions in `run:` scripts
- No `${{ … }}` inside a `run:` script. GitHub expands the expression before the shell runs, so the value becomes script text. Every value (inputs, step outputs, `github.*`, `matrix.*`, secrets) reaches the script through the step's `env:`; `env.X` is read as `$X`. A value is used as a double-quoted variable, unless it is a list of arguments that has to be split on purpose (`$CLIPPY_ARGS` in the clippy step, `$PUBLISH_FLAGS` in the `cargo publish` steps, the audit threshold and `$OMIT_DEV_FLAG` in the `npm audit` / `yarn audit` steps of `security-scan-source.yml` and `npm-audit-autofix.yml`).
- Naming: the input name in upper case (`root_dir` becomes `ROOT_DIR`). Command inputs use `TOOL` for `inputs.tool` and the input name in upper case with the suffix `_SCRIPT` (`INSTALL_SCRIPT`, `LINT_SCRIPT`, `BUILD_MAIN_SCRIPT`), except for names that already end in `script` (`post_build_script` becomes `POST_BUILD_SCRIPT`), because these variables are exported into the caller's build and bare names such as `TEST` are too generic.
- Command inputs are code by design and run through `eval`. The ones appended to `tool` (`install`, `format`, `lint`, `test`, `e2e`, `build_branch`, `build_main`, `post_build_script`) run as `eval "$TOOL $INSTALL_SCRIPT"`, `eval "$TOOL $LINT_SCRIPT"` and so on; `docker_pre` and `release_pre` are whole commands without the `tool` prefix: `docker_pre` runs as `eval "$DOCKER_PRE_SCRIPT"` (in `security-scan-artifacts.yml` and `publish-docker-image.yml`), `release_pre` as `eval "$RELEASE_PRE_SCRIPT"` (in `release-github.yml`). A caller must never fill them from untrusted context (a pull request title, a branch name, issue text).
- Steps that use `eval` need a runner whose default shell is bash (no Windows runners).
- The rule covers `run:` only, not `if:`, `with:`, `name:` or `working-directory:`.
- All workflows follow the rule. In this repository (not in callers) `lint.yml` runs `.github/scripts/check-run-expressions.sh`, which fails on `${{` in a `run:` script, shell comments included. It reads the key only when written as `run:` or `run :` at the start of a line (also after `- `), not in any other form, such as flow style (`{ run: … }`), a quoted or anchored key or a YAML alias, so do not write a `run:` that way.

### Required Permissions for Calling Workflows
**IMPORTANT:** All calling workflows **MUST** include these permissions:

```yaml
jobs:
  build_and_deploy:
    uses: tehw0lf/workflows/.github/workflows/build-test-publish.yml@main
    permissions:
      id-token: write       # REQUIRED - Always needed for OIDC (npm/crates.io Trusted Publishing, SBOM attestation + future integrations)
      attestations: write   # Required for SBOM provenance attestation (npm/yarn builds)
      actions: write        # Required for workflow management
      contents: write       # Required for GitHub releases
      packages: write       # Required for Docker/GHCR publishing
      security-events: write # Required for SARIF uploads (security scanning)
      issues: write         # Required by security-scan-source.yml (scan failure issue)
      pull-requests: write  # Required (npm audit auto-fix job of security-scan-source.yml)
    with:
      # ... inputs
```

**Why is `id-token: write` always required?**
- Currently used for npm and crates.io Trusted Publishing (eliminates need for NPM_TOKEN and CARGO_REGISTRY_TOKEN secrets); PyPI publishing is parked
- Currently used for the SBOM attestation of npm/yarn builds (`attest_sbom` job of `test-and-build.yml`)
- Planned for future OIDC integrations with other publishing targets (Docker registries, etc.)
- Due to GitHub Actions limitations, permissions cannot be conditionally granted in reusable workflows
- Must be set at the top-level calling workflow, even if not publishing to npm or crates.io
- Cannot be controlled with `if` conditions - permissions are evaluated before job execution

**Why is `attestations: write` required?**
- The `attest_sbom` job in `test-and-build.yml` attests SBOM provenance with
  Sigstore and needs it, together with `id-token: write`
- That job is separate from `test_and_build` on purpose: the build job runs
  `npm ci` and the project's scripts, and npm Trusted Publishing only checks the
  caller's workflow file, so an OIDC token there could publish. `attest_sbom`
  only downloads the build and SBOM artifacts and signs
- Only active for `tool: npm` / `tool: yarn` with an `artifact_path`, but must be
  granted regardless — permissions are evaluated before the job runs and cannot
  be conditional
- Omitting it fails the run at startup whatever `tool` is set to: a caller that
  grants less than a called job declares is rejected before any job starts, even
  when the job's `if` would skip it

**Why is `issues: write` required?**
- The `failure_issue` job in `security-scan-source.yml` opens, updates and closes
  the scan failure issue (`open_failure_issue`) and declares `issues: write`
- It must be granted whatever `open_failure_issue` is set to: permissions are
  evaluated before the job's `if`, so a caller that grants less than the called
  workflow declares fails at startup

**Why is `pull-requests: write` required?**
- The `audit_fix` job of `npm-audit-autofix.yml`, called by
  `security-scan-source.yml`, declares it to open the fix pull request
- It must be granted whatever `enable_npm_audit_autofix` or `tool` is set to: a
  caller that grants less than a called job declares fails at startup, even when
  the job's `if` would skip it

**Why is `security-events: write` required?**
- Enables SARIF uploads to GitHub Security tab for code scanning alerts
- Provides centralized security vulnerability tracking across repositories
- Required for Semgrep, Bandit, Trivy, and Grype security reports

### Workflow Input Patterns

**The `workflow_call.inputs` block of `build-test-publish.yml` is the single source of
truth** for the 51 available inputs — read it rather than trusting any list, here or in
the README. The README's "Optional Inputs (complete)" table mirrors it and must be
updated in the same commit whenever an input is added, renamed or removed.

Key parameters:
- `tool`: Determines build system (`npm`, `yarn`, `uv`, `cargo`, `go`, `./gradlew`, `mvn`, `bash`)
- `root_dir`: Project root — required for monorepos, defaults to `.`
- `artifact_path`: Where build outputs are stored/retrieved
- `semgrep_rules`: Semgrep ruleset configuration (default: "auto")
- `trivy_severity`: Minimum severity threshold (default: "MEDIUM,HIGH,CRITICAL")
- `trivy_exit_code`: Fail build on vulnerabilities (default: `1`)
- Platform-specific metadata (`docker_meta`, `xpi_path`, etc.)

**Complete input list** (51; mirror of `workflow_call.inputs` — verify against the
YAML before relying on it):

| Group | Inputs |
|---|---|
| Project | `tool`, `root_dir`, `head_ref`, `runner`, `java_version`, `go_version` |
| Scripts | `install`, `format`, `lint`, `test`, `e2e`, `build_branch`, `build_main`, `post_build_script` |
| Artifacts | `artifact_path` |
| CSP check | `csp_index_html`, `csp_header_file` |
| Docker | `docker_meta`, `docker_namespace`, `registry`, `platforms`, `docker_pre` |
| npm | `libraries`, `library_path`, `npm_namespace`, `cyclonedx_ignore_npm_errors` |
| Python | `publish_python_libraries` |
| Lua | `enable_lua`, `lua_version` |
| Maven | `publish_maven_central`, `maven_central_dry_run` |
| Rust | `rust_version`, `enable_clippy`, `enable_rustfmt`, `clippy_args`, `cargo_features`, `cargo_dry_run`, `cargo_package_name`, `cargo_publish_flags` |
| Extensions | `xpi_path`, `addon_api_url_prefix`, `addon_channel`, `addon_approval_timeout` |
| Release | `publish_github_release`, `release_pre`, `tag_prefix` |
| Security | `semgrep_rules`, `npm_audit_omit_dev`, `npm_audit_severity_threshold`, `trivy_severity`, `trivy_exit_code` |

Script inputs are appended to `tool`, so the value is the subcommand only
(`build_main: "run build"`, not `"npm run build"`). The joined text runs through
`eval` (see "Expressions in `run:` scripts"). Defaults are documented in the
README's input table.

**There is no `event_name` input.** Conditional execution reads `github.event_name`
directly inside the workflow. Passing `event_name:` from a caller is an error — GitHub
rejects unknown inputs to a reusable workflow.

**Input types are enforced; there is no coercion.** A quoted `"true"` passed to a
`type: boolean` input fails the whole run with `startup_failure` before any job
starts — it does not evaluate as truthy, and no step appears in the log. Same for
a quoted number against a `type: number` input. This is verified behaviour, not
inference. `actionlint` does not catch it (it accepts wrong types and even
unknown input names), so the lint gate offers no protection here.

Booleans: `publish_github_release`, `publish_python_libraries`,
`npm_audit_omit_dev`, `enable_clippy`,
`enable_rustfmt`, `enable_lua`, `cargo_dry_run`, `publish_maven_central`,
`maven_central_dry_run`, `cyclonedx_ignore_npm_errors`, and
`enable_sbom_attestation` / `enable_npm_audit_autofix` / `fail_on_warn` /
`open_failure_issue` in the sub-workflows. Numbers: `trivy_exit_code`, `max_duration_minutes`.

When changing an input's type, **update every caller repo first** — unquoted
values are valid under both `string` and the stricter type, so callers can land
ahead of the type change with no breaking window.

**Inputs that gate a job.** Publishing jobs require a `push` event *plus* their own
non-empty input. Missing the second half is the usual cause of "the job silently did
not run":

| Job | Gated on |
|---|---|
| Docker | `docker_meta` |
| npm | `library_path` (**not** `libraries`) |
| PyPI (artifact check only, upload parked) | `tool: uv` **and** `publish_python_libraries: true` |
| Firefox / Thunderbird | `xpi_path` |
| GitHub release | `artifact_path` **and** `publish_github_release: true` |
| crates.io | `tool: cargo` |
| Maven Central | `publish_maven_central: true` (tool must be `./gradlew`; secrets checked at runtime) |

Setting `libraries` without `library_path` publishes nothing at all.

#### GitHub Release Versioning
The tag (`set-git-tag.yml`), the release (`release-github.yml`) and the Docker image tag (`publish-docker-image.yml`) read the version from the same sources, in the same order — no `release_tag` input needed:
- **npm/yarn**: reads `version` from `package.json` via `jq`
- **uv**: reads `version` from `pyproject.toml`
- **cargo**: reads `version` from `Cargo.toml` via `grep`
- **./gradlew**: reads `version=` from `gradle.properties` (no JDK in these jobs; a computed version falls through to the `*.toc` and `VERSION` fallbacks)
- **other tools**: falls back to whichever manifest is present (`pyproject.toml`, `package.json`, `Cargo.toml`)
- **no manifest version**: reads the `## Version:` field of a `*.toc` file (World of Warcraft addons, searched recursively)
- **still no version**: reads a plain `VERSION` file in the repo root

The block that reads these sources is kept identical in the three workflows,
between the `# >>> version-sources` and `# <<< version-sources` comments:
`lint.yml` runs `.github/scripts/check-version-sources.sh` (in this repository only,
not in callers' pipelines) and fails on a difference, so a change to the block
goes into all three copies.

The `tag_prefix` validation and the lines that build the tag name are kept
identical in `set-git-tag.yml` and `release-github.yml`, between the `tag-prefix`
and `tag-name` markers (the log prefix is in the step's `LOG_PREFIX`); the same
workflow checks them.

The `VERSION` file covers ecosystems whose manifest has no version field — Go
(`go.mod`'s `go 1.27.0` is the *language* version and must not be used as a
release version), plus Bash, C and docker-only repos. It is the same convention
prometheus and consul use. The fallback also applies when a manifest exists but
carries no version, e.g. a `pyproject.toml` used only for tool configuration.

A leading `v` is stripped before tagging, so both `0.1.0` and `v0.1.0` in a
`VERSION` file produce the tag `v0.1.0`.

The Docker image tag differs in two ways: when no source yields a version it
falls back to a git ref name that starts with `vX.Y.Z` (`v1.2` does not count),
and it never carries `tag_prefix`. The image is published as `:latest` only,
without a failure, when no version is found (notice), when `v<version>` is not a
valid Docker tag, e.g. because it contains `+` (warning), or when the version tag
already exists in the registry, which is not overwritten (warning). The version
step fails in these cases: `tool: npm` /
`yarn` without `package.json`, a `package.json` it reads from which `jq` cannot
read `version` (e.g. invalid JSON), and a version that contains a control
character.

The pipeline tags `<tag_prefix>vX.Y.Z` (`tag_prefix` is empty by default) and creates a release with the same tag. If the tag already exists, the tag step warns and skips it; if the release already exists, the release step skips it. Bump the version in the manifest to create a new release.

**Example usage:**
```yaml
uses: ./.github/workflows/build-test-publish.yml
with:
  publish_github_release: true
  # No release_tag needed — version is read from package.json / pyproject.toml
```

### Publishing Triggers
Publishing only occurs on:
- `push` events (typically main branch)
- When required secrets are available
- When relevant input parameters are provided
- When the `build` artifact exists, for the workflows that need it (see "Artifact Management")

### Multi-language Support
The workflows dynamically adapt based on `tool` parameter:
- **npm/yarn**: Node.js as pinned by `node-version` in `test-and-build.yml`, package-lock.json/yarn.lock caching
- **uv**: Python setup from pyproject.toml, uv.lock caching
- **cargo**: Rust toolchain from `rust_version` (default `stable`), caching of the cargo registry, git and `target` directories (`target` at the repository root and in `root_dir`) keyed on `Cargo.lock`, rustfmt and clippy checks on by default (`enable_rustfmt`, `enable_clippy`)
- **go**: Go from `go.mod`, or `go_version` when set; module caching only when `go.sum` exists
- **./gradlew**: JDK 25 Temurin by default (`java_version`), Gradle caching — JDK 25 needs Gradle 9.1+
- **mvn**: JDK 25 Temurin by default (`java_version`), Maven repository caching
- **bash**: Shell script execution with basic environment setup

### Artifact Management
`test-and-build.yml` uploads the build artifact, named `build`, only when
`artifact_path` is set. The publishing workflows do not handle it the same way:
some check for it with `softwareforgood/check-artifact-v4-existence`, some of
those download it with `actions/download-artifact`, and a missing artifact skips
steps in one and fails the job in another. The check reports `false` for a
failed download as well, so `publish-docker-image.yml`,
`publish-npm-libraries.yml` and `release-github.yml` confirm that the artifact is
really missing and fail the job when an existing artifact cannot be downloaded.

| Workflow | Checks | Downloads | `artifact_path` set, artifact missing | `artifact_path` empty |
|---|---|---|---|---|
| `publish-docker-image.yml` | yes, once, in a job before the matrix | yes, in each matrix leg; a leg whose download fails afterwards fails | the build and push steps are skipped, the job does not fail | builds the image without an artifact |
| `publish-npm-libraries.yml` | yes | yes, below `root_dir` | both publish steps are skipped, the job does not fail | no `build` artifact is uploaded, so both publish steps are skipped |
| `release-github.yml` | yes | yes | the release steps are skipped, the job does not fail | the orchestrator does not call it |
| `publish-crates-io.yml` | yes | yes, except when `artifact_path` lies in `target` | the job fails | publishes from the checkout |
| `publish-python-libraries.yml` | yes | no | the job fails | the check does not fail the job; nothing is uploaded either way (the upload is parked) |
| `publish-firefox-extension.yml` | no | no | not affected: zips the checkout into `xpi_path` | not affected |
| `publish-maven-central.yml` | no | no | not affected: Gradle builds and publishes from the checkout | not affected |

### Automated Maintenance
Dependency updates are split between two bots with **no overlap**, so the same
change is never proposed twice:

| Bot | Scope | Config |
|---|---|---|
| Dependabot | `uses:` action references (SHA pins) | `.github/dependabot.yml` |
| Renovate | version pins **inside** workflow steps | `renovate.json` |

**Dependabot** handles GitHub Actions versions on a weekly schedule.

**Renovate** covers what Dependabot structurally cannot see: versions that live
in `run:` commands, `with:` inputs and workflow input defaults. Without it these
pins silently rot — Trivy was once 5.5 months out of date while all 22 actions
stayed current, because nothing was watching it.

`renovate.json` sets `enabledManagers: ["custom.regex"]`, which is what keeps
Renovate off the `uses:` lines that Dependabot owns. **Do not add
`github-actions` to `enabledManagers`** unless Dependabot is removed first.

Renovate's custom managers track:
- **Trivy** — the `TRIVY_VERSION` of the downloaded binary (without `v`), the
  matching `actions/cache` key, and the `version:` input of
  `aquasecurity/trivy-action`. All three are grouped into one PR so every scan
  job keeps running the same engine version. `lint.yml` runs
  `.github/scripts/check-trivy-pins.sh` (in this repository only) and fails when
  the pins differ or one of them cannot be read; a new way of pinning Trivy
  needs a change to that script and to `renovate.json`.
- **semgrep / bandit** — `pip install <tool>==<version>`, grouped together.
  Extras such as `bandit[toml]` are preserved on update.
- **Node.js** — `node-version:` / `node_version:` inputs and the
  `npm-audit-autofix.yml` default. Major updates are disabled so the pin stays
  on the active LTS line rather than jumping to an odd/current release.
- **npm CLI** — the `npm install -g npm@<major>` pin; minor/patch updates are
  disabled since the pin only expresses a major.
- **Java** — the `java_version` input default in `test-and-build.yml` /
  `build-test-publish.yml` / `publish-maven-central.yml`.
  All defaults are the same major (25) and a caller may ask for another one
  through `java_version`. A major update is never opened on its own: it waits as a
  checkbox in the Dependency Dashboard (`dependencyDashboardApproval`) until
  someone asks for the PR. Changing the default major is a deliberate, tested
  change — JDK 25 needs Gradle 9.1+, so a caller with an older
  Gradle wrapper has to pass a `java_version` its wrapper supports. The pins
  express a major
  only, so `extractVersionTemplate` cuts the datasource's full versions
  (`21.0.12+101.0.LTS`) down to the major — without it Renovate tries to write
  the full version into the pin and the branch fails with "update failure".

**When adding a new pinned tool version to a workflow, add a matching custom
manager** — otherwise the pin is invisible to both bots and will go stale.

### Recent Optimizations (Phase 1-8)
Key improvements made to the workflow suite:
1. **Artifact clarity**: Added descriptive suffixes to the names of the artifact upload steps
2. **Output cleanup**: Removed unused workflow outputs
3. **Validation**: Added explicit artifact validation in Python workflow
4. **Resilience**: Added fail-fast: false to Docker matrix builds
5. **Playwright support**: Extended config detection to .ts, .js, and .mjs variants
6. **Code reduction**: Refactored summary workflow (67% line reduction)
7. **Automation**: Added Dependabot for weekly action updates
8. **OIDC Integration**: Migrated npm and Python publishing to Trusted Publishing (eliminates NPM_TOKEN and UV_TOKEN secret requirements; the Python upload is parked since)
9. **Security Scanning**: Implemented triple-layer defense-in-depth security with free open-source tools (Semgrep, Bandit, pip-audit, npm audit, Trivy, Grype)
10. **Post-Publish Verification**: Added dedicated workflow to scan published Docker images from registry (prevents timing issues and authentication failures)
11. **Automatic release versioning**: Removed `release_tag` and `overwrite_release` inputs; version is now read from the manifest (package.json / pyproject.toml) and used as the git tag — forces proper semver and auto-generates release notes

### Known Correct Patterns (Do Not Change)
These patterns are intentionally designed and verified as correct:
- Docker, crates.io, GitHub release and `security-scan-artifacts.yml` download the build artifact to `artifact_path` without the `root_dir` prefix (crates.io skips the download for a path in `target`)
- NPM workflow uses root_dir prefix (required for Nx monorepos)
- Tool-specific caching already optimized with ${{ inputs.tool }} in cache keys
- npm dry-run serves validation purpose (catches errors before publish)
- All checkout steps are necessary for their specific purposes