---
name: menustat-release
description: Cut MenuStat releases from the repository root, including docs, signed/notarized app packaging, DMG and zip assets, GitHub release upload, and verification.
---

# MenuStat Release Skill

Use this skill when working from the MenuStat repository root, especially for
release prep, install docs, notarization, GitHub Releases, screenshots, app
icon, or launch-at-login distribution work.

## Repo

- GitHub: `adhishthite/menustat`
- Bundle ID: `com.adhishthite.MenuStat`
- Apple ID: configured in GitHub Actions secret `APPLE_ID`
- Team ID: configured in GitHub Actions variable `APPLE_TEAM_ID`
- Signing identity: configured in GitHub Actions variable `DEVELOPER_ID_SIGNING_IDENTITY`
- Notary profile: configured in GitHub Actions variable `NOTARY_PROFILE`
- Target: Apple Silicon, macOS 26 or later.
- Current release artifacts: notarized DMG, app zip, versioned arm64 CLI
  tarball, SHA-256 checksums, and stable aliases including the notarized CLI
  zip. Both local and release app bundles contain `MenuStatApp` and
  `menustat` under `Contents/MacOS/`.
- CI/CD release workflow: `.github/workflows/release.yml`
- CI/CD setup docs: `docs/releasing.md`
- Repository visibility: public.
- CODEOWNERS: `.github/CODEOWNERS` owns all paths with `@adhishthite`.
- `main` is protected: PR required, CODEOWNER review required, one approval
  required, `Format / Lint / Build / Test` required, branch must be up to date,
  stale reviews are dismissed, conversations must be resolved, linear history is
  required, force-pushes and branch deletion are blocked, admins are not
  enforced.

## Release Checklist

1. Inspect state:
   ```bash
   git status --short
   gh release list --limit 10
   ```

2. Update source/docs as needed:
   - README and website install links should use stable latest assets:
     `https://github.com/adhishthite/menustat/releases/latest/download/MenuStat.dmg`
     and `https://github.com/adhishthite/menustat/releases/latest/download/MenuStatCLI.zip`.
   - Always review `website/app/page.tsx` for copy changes whenever the release
     includes user-facing behavior, version changes, screenshots, install
     instructions, supported hardware or macOS requirements, or visible app UI.
     Update the website copy in the same release PR when it would otherwise
     describe stale product behavior. If no website copy needs to change, say so
     explicitly in the PR/release notes.
   - Website display text may still show the version being released.
   - If packaging behavior changes, update `script/package_release.sh`.
   - If GitHub Actions upload behavior changes, update `.github/workflows/release.yml`.
   - Keep generated `dist/` files out of git.

3. Run `make verify`. It runs `make check`, assembles and ad-hoc signs
   `.build/bundle/MenuStat.app`, then checks its metadata, signature, and
   CLI JSON schema. It leaves running copies of MenuStat up.

4. Build, sign, notarize, staple, and package:
   ```bash
   MARKETING_VERSION=X.Y.Z BUILD_NUMBER=N TEAM_ID=<team-id> NOTARY_PROFILE=<profile> make package-release
   ```

5. Verify artifacts:
   ```bash
   spctl --assess --type execute --verbose dist/work/MenuStat.app
   spctl --assess --type open --context context:primary-signature --verbose dist/MenuStat-X.Y.Z.dmg
   shasum -a 256 dist/MenuStat-X.Y.Z.dmg dist/MenuStat-X.Y.Z.zip dist/menustat-X.Y.Z-macos-arm64.tar.gz
   ```

6. Commit and open a PR for code/docs changes:
   ```bash
   branch="codex/release-X.Y.Z"
   git checkout -b "$branch"
   git add <changed files>
   git commit -m "<release-related message>"
   git push -u origin "$branch"
   gh pr create --base main --head "$branch" \
     --title "<release-related title>" \
     --body "<release summary and validation>"
   ```

   Merge the PR after the required `Format / Lint / Build / Test` check and
   CODEOWNER review pass. Then sync local `main` before tagging:
   ```bash
   git checkout main
   git pull --ff-only origin main
   ```

7. Create a GitHub Release for a new tag. Use the GitHub Actions workflow when
   configured. For manual publishing, prepare the versioned checksum manifest
   and stable aliases as described in `docs/releasing.md` before creating the
   release:
   ```bash
   gh release create vX.Y.Z \
     dist/MenuStat-X.Y.Z.dmg \
     dist/MenuStat-X.Y.Z.zip \
     dist/menustat-X.Y.Z-macos-arm64.tar.gz \
     dist/MenuStat-X.Y.Z-SHA256SUMS.txt \
     dist/MenuStat.dmg \
     dist/MenuStat.zip \
     dist/MenuStatCLI.zip \
     dist/MenuStat-checksums.txt \
     --target main \
     --title "MenuStat X.Y.Z" \
     --notes-file /path/to/release-notes.md \
     --latest
   ```

   If GitHub Actions secrets are configured, prefer pushing a tag instead:
   ```bash
   git tag vX.Y.Z
   git push origin vX.Y.Z
   ```

8. Verify uploaded assets:
   ```bash
   gh release view vX.Y.Z --json tagName,name,url,isDraft,isPrerelease,assets,publishedAt,targetCommitish
   rm -rf /tmp/menustat-release-check-X.Y.Z
   mkdir -p /tmp/menustat-release-check-X.Y.Z
   gh release download vX.Y.Z --dir /tmp/menustat-release-check-X.Y.Z
   (cd /tmp/menustat-release-check-X.Y.Z && shasum -a 256 -c MenuStat-X.Y.Z-SHA256SUMS.txt)
   ```

9. Verify public latest-download URLs:
   ```bash
   gh repo view adhishthite/menustat --json visibility,isPrivate,url
   curl -I -L https://github.com/adhishthite/menustat/releases/latest/download/MenuStat.dmg
   curl -I -L https://github.com/adhishthite/menustat/releases/latest/download/MenuStatCLI.zip
   curl -L -s https://menustat.adhishthite.vercel.app |
     rg -o 'releases/latest/download/MenuStat[^\"]+|vX.Y.Z'
   ```

10. Clean up merged release branches when appropriate:
    ```bash
    git branch -d codex/release-X.Y.Z
    git push origin --delete codex/release-X.Y.Z
    ```

## Repository Governance

Do not assume direct pushes to `main` are acceptable. `main` is protected and
normal code/docs changes should land through a PR. A release tag may still be
pushed from the reviewed `main` commit to trigger `.github/workflows/release.yml`.

Before changing policies, inspect current state:

```bash
gh repo view adhishthite/menustat --json nameWithOwner,visibility,isPrivate,defaultBranchRef
cat .github/CODEOWNERS
gh api repos/adhishthite/menustat/branches/main/protection \
  --jq '{required_status_checks, required_pull_request_reviews, enforce_admins, required_linear_history, allow_force_pushes, allow_deletions, required_conversation_resolution}'
```

Current intended protection:

- Require pull requests before merging.
- Require `Format / Lint / Build / Test`.
- Require branch to be up to date before merge.
- Require one approval and CODEOWNER review.
- Dismiss stale reviews.
- Require conversation resolution.
- Require linear history.
- Disable force-pushes and branch deletion.
- Leave admin enforcement off for owner recovery.

## Stable Download URLs

Versioned assets preserve immutable release history. The workflow fails if the
tag already has any one of these files. Bump to a new patch version when
rebuilding a release.

- `MenuStat-X.Y.Z.dmg`
- `MenuStat-X.Y.Z.zip`
- `menustat-X.Y.Z-macos-arm64.tar.gz`
- `MenuStat-X.Y.Z-SHA256SUMS.txt`

Each release has its own stable aliases: `MenuStat.dmg`, `MenuStat.zip`,
`MenuStatCLI.zip`, and `MenuStat-checksums.txt`. The website and README use
`releases/latest/download/MenuStat.dmg` and
`releases/latest/download/MenuStatCLI.zip`. GitHub resolves those paths on
the newest release designated as latest. Use `--clobber` only when updating
stable aliases.

## Notes

- Do not ask for or print Apple passwords. In CI, the notary credential is
  created from GitHub Actions secrets and variables.
- Prefer `.dmg` as the primary README install artifact. Keep `.zip` attached as
  an alternate asset.
- The repo must be public for website, Slack, and X download links to work for
  unauthenticated users.
- The release script notarizes the app first, staples it, builds the DMG, signs
  the DMG, notarizes the DMG, staples the DMG, and verifies Gatekeeper.
- If `hdiutil verify` races the new DMG, `package_release.sh` includes retry
  logic.
- For live screenshots, launch the app with `make run` when stopping the active
  instance is authorized. Open the menu-bar panel and capture the window into
  `docs/screenshots/`. The rendering tests also accept
  `MENUSTAT_PANEL_SCREENSHOT_PATH` for sample-data captures.
