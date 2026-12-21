---
name: signed-release
description: Make a signed release of this project (Authenticode signing of exe, setup.exe with its uninstaller and msi through mvrCommon's tools\sign-certumcloud.ps1), or a test run of one. Use when the user types /signed-release, asks to release, publish or sign the app, asks for a test run of a (signed) release, or asks whether the release files are signed.
---

# Signed release

Every published Windows binary of this project (exe, setup.exe and its uninstaller, msi) is signed with
`3thParty\mvrCommon\tools\sign-certumcloud.ps1` (Authenticode, SHA-256, RFC 3161 timestamp), called by the project's
own release script. Read the script header for its options. Nothing about the certificate is in git: the thumbprint
comes from `MVR_SIGN_THUMBPRINT`, a project `-ConfigFile`, or `%APPDATA%\mvrCommon\signing.json`.

Arguments: `test` (default when the user did not clearly ask to publish) builds and verifies everything but
publishes nothing; `publish` also creates the GitHub release.

## Steps

1. **Find the release command** in this project's CLAUDE.md (for example `tools\make-release.ps1 [-Publish]`, or
   separate zip and installer scripts). If the release script does not call `sign-certumcloud.ps1` yet, stop and
   report: adding signing is its own issue and commit (see mvrCommon `docs\conventions.md`, Releases).
2. **Preconditions.**
   - `git status`: clean and in sync with origin. Changes that are not yours: stop and tell the user.
   - The work for this release is committed and pushed, its issues closed as completed (they go under Resolved
     issues in the notes). Signing being added in this release? Then that has its own issue too.
   - `powershell -File 3thParty\mvrCommon\tools\sign-certumcloud.ps1 -IsConfigured` must print `yes`. If it prints
     `no`, ask the user whether to continue unsigned; never publish unsigned without that answer.
   - For the Certum cloud certificate: ask the user to start SimplySign Desktop and log in (code from the phone
     app) before the first signing step. Signing fails with a clear error when it is not logged in.
3. **Build and sign** with the project's release script, without publishing. Note side effects to report: build
   counters go up, an after-build hook may copy the exe somewhere.
4. **Verify every file** (do not trust the script's own summary alone):
   - `Get-AuthenticodeSignature <file>` is `Valid` and `signtool verify /pa /v <file>` succeeds, with a timestamp,
     for the exe, the setup.exe and the msi.
   - The exe inside the portable zip (extract to a temp folder) is signed.
   - Setup: install for the current user only (`/CURRENTUSER /VERYSILENT` for Inno Setup) when the project allows
     that, check the installed exe and `unins000.exe`, then uninstall it again. Do not install per machine.
   - Files the project leaves unsigned on purpose (CLAUDE.md says which, for example a hash-pinned DLL) stay so.
   - The SHA-256 sums printed by the script and in `SHA256SUMS.txt` match the signed files.
5. **Publish** only with `publish` (or an explicit request): run the release script with its publish switch,
   then check the GitHub release: every asset present (also `version.json`), the notes list the resolved issues
   and say that the files are signed.
6. **Report** in the user's language: version, signature status per file (exe, zip exe, setup, uninstaller, msi),
   certificate subject and timestamp, SHA-256, side effects, and the release URL when published.

If a script needs fixing: create an issue, fix it, build again, commit with `Fixes #n` and push, before the release.
A fix in `sign-certumcloud.ps1` itself belongs in mvrCommon (see the mvrcommon skill).
