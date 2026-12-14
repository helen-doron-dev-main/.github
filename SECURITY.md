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
- **Weekly**: every Tuesday at 10:00 UTC, against staging. A baseline scan covers the admin web app and the API host. API scans cover each backend OpenAPI spec (`kangi2`, `stream`, `flash_cards`) and include active attacks such as injection, XSS and path traversal. The run is skipped when staging is down.
- **Full scans**: `zap-full.yml` is available but not scheduled, because the weekly API scans already run the active checks and the admin app is a static single-page app. Run it before major releases.
- **Known gap**: scans run without a login, so most API endpoints only return 401. An authenticated scan needs a staging test user.
- **Scope**: web apps and APIs reachable from the internet. Unity client apps are out of scope (see `docs/security/unity-apps-security.md`).

### Vulnerability management

- **Critical/High**: fix within 30 days.
- **Medium**: fix within 90 days.
- **Low**: tracked and reviewed every quarter.

### Privacy and PII (ISO 27701)

- **Data classification**: each repo records whether it processes PII, through the `data_classification` and `privacy_impact` inputs of the scan workflows.
- **Privacy impact**: the security finding issue template has a required privacy impact field.
- **Retention**: scan artifacts are kept for 400 days, the GitHub maximum for private repos. The org's GitHub Actions retention setting has to allow it. Until an org owner raises that setting from 45 days, GitHub deletes artifacts after 45.

## Reporting a vulnerability

Please report security vulnerabilities to ofir.b@helendorongroup.com.

## Evidence and audit trail

- Semgrep (JSON and SARIF) and ZAP reports are stored as GitHub Actions artifacts (see Retention).
- Blocked deploys and weekly findings post to Slack.
- The weekly ZAP scans keep one open issue per target or spec, labeled `security`, and update it each week.
- SAST findings that block a deploy are fixed before release; the failed run and the fixing commit are the record. Other findings get an issue from the "Security Finding" template, which adds the `security` label.
- A monthly report (`security-report.yml`) counts the `security` issues for the audit.
- Fixes link to their issue from the pull request.

_Last reviewed: 2026-12-14_
_Next review: 2027-06-14_
