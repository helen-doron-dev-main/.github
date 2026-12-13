# File overview

A short description of every file, then how app repos call the shared workflows.

---

[docs/4 Week SAST and DAST Plan.md](../docs/4%20Week%20SAST%20and%20DAST%20Plan.md)  
This document is the master rollout plan for building ISO 27001/27701 audit evidence using automated SAST and DAST. It defines four implementation stages over a month, tying each stage to specific ISO control objectives and emphasizing repeatable, documented processes rather than perfect coverage.

It also serves as a template source for the workflows in this repo, embedding example GitHub Actions YAML for Semgrep and OWASP ZAP. The text explicitly calls out required artifacts, data classification, privacy impact notes, and retention policies, which are essential for auditability. In practice, this file is the blueprint for all other files in the workspace.

---

[docs/security/SECURITY.md](../docs/security/SECURITY.md)  
This is the organization’s security policy for secure development and testing. It defines SAST and DAST cadence, scope, tools, and remediation SLAs, plus how findings are tracked for audit evidence.

It also incorporates ISO 27701 privacy evidence requirements (data classification and privacy impact tracking) so that the security program produces audit‑ready artifacts. The last‑reviewed and next‑reviewed dates provide governance traceability.

---

[docs/security/unity-apps-security.md](../docs/security/unity-apps-security.md)  
This document is a scope statement for Unity apps. It explains why DAST is not applicable to client‑side Unity distributions and establishes SAST as the primary control.

It also documents dependency and privacy considerations, including that Unity apps are treated as non‑PII by default unless they explicitly collect user data. This is used as evidence for the ISO 27701 privacy posture of Unity‑based products.

---

[.github/ISSUE_TEMPLATE/security-finding.yml](../.github/ISSUE_TEMPLATE/security-finding.yml)  
This GitHub issue template standardizes security findings across repos. It captures `severity`, `source`, and `CWE`, plus narrative `description` and `remediation` fields, ensuring consistent reporting.

It is primarily filled in by humans when creating a new Security Finding issue in GitHub (developers, security reviewers, or triage). It is not automatically populated by default.

It also embeds a required privacy impact field aligned to ISO 27701, and provides a target remediation date placeholder tied to SLA expectations. No workflow explicitly references this template file; It is only for developers to use.

---

[.zap/rules.tsv](../.zap/rules.tsv)  
Maps ZAP alert IDs to `IGNORE`, `WARN` or `FAIL`. It drives the DAST gate: with `fail_action: true` a job fails only when a `FAIL` row fires, never on `WARN`. Most `FAIL` rows are active-scan rules (injection, XSS, path traversal), so they apply to API and full scans. Three passive rows (10062 PII disclosure, 10024 sensitive data in URL, 10105 weak authentication) can also fail a baseline scan.

A caller can pass its own rules file. `scripts/zap-rules.sh` merges it, and the shared `IGNORE` rows for 40026 (crashes API scans) and 90022 always override the caller's rows for those IDs. The file must stay tab separated with a trailing newline.

---

[SEMGREP_VERSION](../SEMGREP_VERSION)  
The pinned Semgrep version. CI installs it with pip and `scripts/run-local.sh` uses the matching Docker tag, so both run the same engine.

---

[semgrep-configs.txt](../semgrep-configs.txt)  
The base Semgrep packs: `p/security-audit`, `p/secrets`, `p/owasp-top-ten` and `p/github-actions`. The workflow and `scripts/run-local.sh` both read it through `scripts/semgrep-scan.sh`, so edit rules here only. A pack the registry does not know fails the scan.

---

[scripts/semgrep-scan.sh](../scripts/semgrep-scan.sh)  
Runs Semgrep with metrics off, using the base packs plus extras, include/exclude globs, an optional baseline commit and an optional severity gate. Severities `CRITICAL` and `HIGH` count as `ERROR`, `MEDIUM` as `WARNING`, `LOW` as `INFO`, and anything unknown as `ERROR`. It exits 0 when nothing blocks, 1 on blocking findings and 2 on a Semgrep or config error.

---

[scripts/zap-normalize-openapi.py](../scripts/zap-normalize-openapi.py)  
Rewrites a JSON OpenAPI spec so ZAP imports every operation: it folds the server path into each path, points the spec at the target origin, drops path-level `servers` and adds missing parameter schemas. Without it, a real 67-path spec imported 0 URLs; with it, 104.

---

[scripts/zap-rules.sh](../scripts/zap-rules.sh)  
Builds the rules file for a ZAP run from the shared file and an optional caller file (see `.zap/rules.tsv`).

---

[scripts/run-local.sh](../scripts/run-local.sh)  
Runs the same checks on a laptop through Docker: `sast <repo> <out>`, `zap-baseline <url> <out>` and `zap-api <openapi-json-url-or-file> <out>`. Targets on `localhost` are rewritten to `host.docker.internal`. Exit codes match CI. `sast` exits 1 on findings at or above `FAIL_ON_SEVERITY` (report only when unset) and 2 on a Semgrep error. The `zap-*` modes exit 1 when a `FAIL` rule fires and `ZAP_FAIL_ACTION=true`, and nonzero when ZAP fails or writes no report.

---

[.github/workflows/reusable-semgrep.yml](../.github/workflows/reusable-semgrep.yml)  
The one reusable SAST workflow. It checks the caller repo out into `src/`, loads the shared script and rule list at `shared_ref`, installs the pinned Semgrep and writes a severity table to the step summary. It fails when findings reach `fail_on_severity` and also whenever Semgrep itself fails, and the summary says which of the two happened.

With `baseline_ref` empty it passes the PR base sha as `--baseline-commit` on pull requests, so only new findings count, and runs a full scan on every other event. An all-zero or unreachable baseline falls back to a full scan with a warning. JSON and SARIF reports go to artifacts. There is no SARIF upload to code scanning: that needs GitHub Advanced Security on private repos.

---

[.github/workflows/reusable-zap-baseline.yml](../.github/workflows/reusable-zap-baseline.yml)  
The reusable DAST workflow for `baseline`, `api` and `full` ZAP scans. For `api` it downloads the spec, normalizes it to the origin of `target_url` and scans the file. The active scan is capped by `max_scan_minutes` and the job by `timeout_minutes`.

It fails when ZAP writes no readable report, and on a `FAIL` rule when `fail_action` is true. Artifact names include the scan type, the target and the run attempt. Issue writing is off by default. When it is on, the caller must grant `issues: write`, and the issue gets the `security` label.

---

[.github/workflows/security-report.yml](../.github/workflows/security-report.yml)  
This workflow generates a monthly security report using `actions/github-script`. It queries issues labeled `security`, counts open and closed findings over the last 30 days, and produces an ISO-aligned narrative summary.

It writes the report to the job summary and uploads it as an artifact with long retention (365 days), serving as audit evidence. It also references evidence locations for SAST/DAST artifacts and policy documentation.

---

[.github/workflows/sast-node.yml](../.github/workflows/sast-node.yml), [sast-react.yml](../.github/workflows/sast-react.yml), [sast-flutter.yml](../.github/workflows/sast-flutter.yml), [sast-unity.yml](../.github/workflows/sast-unity.yml)  
Per-stack wrappers around `reusable-semgrep.yml`. Node adds `p/javascript`, `p/typescript` and `p/nodejs`. React adds `p/javascript`, `p/typescript` and `p/react`. Flutter adds nothing because Semgrep has no Dart pack, and the base `p/secrets` rules already match `.dart` files. Unity adds `p/csharp` and excludes `.meta` files and the `Library`, `Temp` and `Logs` folders.

Each passes `fail_on_severity`, `baseline_ref` and `exclude_paths` through, returns the gate outputs and records data classification notes.

---

[.github/workflows/dast-backend.yml](../.github/workflows/dast-backend.yml), [dast-web.yml](../.github/workflows/dast-web.yml), [zap-full.yml](../.github/workflows/zap-full.yml)  
Wrappers around `reusable-zap-baseline.yml`. `dast-backend` runs an API scan and a baseline scan, `dast-web` runs a baseline scan and `zap-full` runs a full scan for scheduled deep checks.

---

## How callers use this

Pin the workflow and `shared_ref` to the same ref. A reusable workflow cannot read the ref it was called at, so the scan script and rules load from `shared_ref` (default `main`). The wrappers call their siblings at `@main` with `shared_ref: main`, so call them at `@main`.

`reusable-semgrep.yml` inputs:

- `additional_configs`: extra packs, space separated, e.g. `p/nodejs p/typescript`.
- `fail_on_severity`: empty for report only, else `ERROR`, `WARNING` or `INFO`.
- `baseline_ref`: sha to compare against. Empty means the PR base sha on `pull_request` and a full scan otherwise. An all-zero or unreachable sha falls back to a full scan with a warning.
- `exclude_paths`: paths or globs to skip, newline or comma separated.
- Also `include`, `shared_ref`, `artifact_retention_days`, `data_classification` and `privacy_impact`.

Outputs:

- `blocking_count`: findings at or above the threshold, `0` in report-only mode.
- `total_count`: all findings after baselining.
- `summary`: one line like `ERROR=0 WARNING=95 INFO=1`.
- `status`: `pass`, `findings` or `tool_error`.

The job fails when `blocking_count` is above 0, and also when Semgrep errors (bad config, unknown pack, registry unreachable). On a tool error the counts are empty, `summary` is `TOOL_ERROR` and `status` is `tool_error`. When setup fails before the scan, every output is empty.

A minimal caller that blocks deploys and posts to Slack:

```yaml
jobs:
  sast:
    uses: helen-doron-dev-main/.github/.github/workflows/reusable-semgrep.yml@main
    with:
      shared_ref: main
      additional_configs: 'p/javascript p/typescript p/nodejs'
      fail_on_severity: ERROR

  notify:
    needs: sast
    if: always() && needs.sast.result != 'success'
    runs-on: ubuntu-latest
    steps:
      - env:
          SUMMARY: ${{ needs.sast.outputs.summary }}
          BLOCKING: ${{ needs.sast.outputs.blocking_count }}
        run: echo "Semgrep blocked the deploy: blocking=${BLOCKING:-unknown} ${SUMMARY}"

  deploy:
    needs: sast
    runs-on: ubuntu-latest
    steps:
      - run: echo deploy
```

`deploy` runs only when `sast` succeeds, so a finding and a tool error both stop it.
