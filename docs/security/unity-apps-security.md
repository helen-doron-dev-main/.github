# Unity Applications Security Testing

## Scope

Unity applications are client-side apps distributed through app stores. Dynamic Application Security Testing (DAST) does not apply to them.

## Security controls applied

1. **SAST**: Unity repos call `sast-unity.yml`, which runs Semgrep on pull requests and on a schedule.
   - Rules: the base packs in `semgrep-configs.txt` (`p/security-audit`, `p/secrets`, `p/owasp-top-ten`, `p/github-actions`) plus `p/csharp`.
   - Skipped: `.meta` files and the `Library`, `Temp` and `Logs` folders.
   - Evidence: GitHub Actions artifacts (retention as in `SECURITY.md`).

2. **Backend API**: Unity apps talk to the backend API, which gets weekly DAST scans against staging (see `SECURITY.md`).

3. **Secrets**: the `p/secrets` pack catches credentials hardcoded in client code.

4. **Dependency scanning**: not in place yet.

5. **Privacy (ISO 27701)**: Unity client apps are classified as non-PII by default, unless the app explicitly collects user data.

_Last reviewed: 2026-12-14_
