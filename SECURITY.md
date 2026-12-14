# Security Policy

## Secure development lifecycle

Automated security testing is part of our SDLC under ISO 27001 (A.14.2) and the ISO 27701 privacy requirements. The shared workflows live in this repo under `.github/workflows`.

### Static analysis (SAST)

- **Tool**: Semgrep, version pinned in `SEMGREP_VERSION`.
- **Rules**: the packs in `semgrep-configs.txt` (security audit, secrets, OWASP Top 10, GitHub Actions), plus language packs added by each repo's wrapper.
- **Pull requests**: scans only the code a PR changes, compared with its base. An `ERROR` finding fails the check.
- **Deploys**: every push to `staging` or `master` runs a full scan before the build. An `ERROR` finding or a Semgrep failure blocks the deploy and posts to the matching Slack channel (staging or production).
- **Weekly**: a full report-only scan every Tuesday at 10:00 UTC. Findings post to the staging Slack channel.

### Dynamic analysis (DAST)

- **Tool**: OWASP ZAP, with alert rules in `.zap/rules.tsv`.
- **Weekly**: a baseline scan of the admin web app and an API scan of the backend OpenAPI spec, both against staging, every Tuesday at 10:00 UTC. The run is skipped when staging is down.
- **Full scans**: `zap-full.yml` is available but not scheduled. Run it before major releases.
- **Scope**: web apps and APIs reachable from the internet. Unity client apps are out of scope (see `docs/security/unity-apps-security.md`).

### Vulnerability management

- **Critical/High**: fix within 30 days.
- **Medium**: fix within 90 days.
- **Low**: tracked and reviewed every quarter.

### Privacy and PII (ISO 27701)

- **Data classification**: each repo records whether it processes PII, through the `data_classification` and `privacy_impact` inputs of the scan workflows.
- **Privacy impact**: the security finding issue template has a required privacy impact field.
- **Retention**: scan artifacts are kept for 45 days, the org's GitHub Actions limit. Download the reports you need for an audit before they expire.

## Reporting a vulnerability

Please report security vulnerabilities to ofir.b@helendorongroup.com.

## Evidence and audit trail

- Semgrep (JSON and SARIF) and ZAP reports are stored as GitHub Actions artifacts for 45 days.
- Blocked deploys and weekly findings post to Slack.
- Findings are not opened as issues automatically. Whoever triages a finding opens an issue with the "Security Finding" template, which adds the `security` label.
- Fixes link to their issue from the pull request.

_Last reviewed: 2026-12-14_
_Next review: 2027-06-14_
