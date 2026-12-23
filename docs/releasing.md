# Releasing MenuStat

MenuStat releases are built by GitHub Actions when a `vX.Y.Z` tag is pushed, or
manually from the **Release** workflow in GitHub Actions.

The workflow builds, signs, notarizes, staples, verifies, and publishes four
versioned assets:

- `MenuStat-X.Y.Z.dmg`
- `MenuStat-X.Y.Z.zip`
- `menustat-X.Y.Z-macos-arm64.tar.gz`
- `MenuStat-X.Y.Z-SHA256SUMS.txt`

If a release for the tag already contains any of these versioned assets, the
workflow refuses to publish it again. Bump to a new patch version and use a new
tag. When an existing release has no versioned assets, the workflow uploads
them without clobbering and can refresh its stable aliases.

Each release owns its own stable aliases: `MenuStat.dmg`, `MenuStat.zip`,
`MenuStatCLI.zip`, and `MenuStat-checksums.txt`. GitHub's
`releases/latest/download` URLs resolve those names on the newest release
designated as latest. The aliases on older releases remain available by tag.

The app and CLI require Apple Silicon and macOS 26 or later. The app bundle has
`MenuStatApp` and `menustat` under `MenuStat.app/Contents/MacOS/`, plus
`Contents/Resources/AppIcon.icns`. Local staging and signed release builds
use the same layout, with `CFBundleExecutable` set to `MenuStatApp`. The
workflow verifies the SwiftPM lockfile and runs the quality gate before signing.

Run `make verify` locally to run the quality gate and smoke-test the signed
staging bundle at `.build/bundle/MenuStat.app`. This leaves any running copy up.

## Required GitHub Configuration

Set these in **GitHub → Settings → Secrets and variables → Actions**:

Secrets:

| Secret | Purpose |
|---|---|
| `APPLE_ID` | Apple ID email used for notarization. |
| `APPLE_APP_SPECIFIC_PASSWORD` | App-specific password for the Apple ID. |
| `DEVELOPER_ID_CERTIFICATE_BASE64` | Base64-encoded `.p12` Developer ID Application certificate. |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | Password used when exporting the `.p12`. |
| `KEYCHAIN_PASSWORD` | Any strong password used for the temporary CI keychain. |

Variables:

| Variable | Purpose |
|---|---|
| `APPLE_TEAM_ID` | Apple Developer Team ID used for notarization. |
| `DEVELOPER_ID_SIGNING_IDENTITY` | Full Developer ID Application signing identity. |
| `NOTARY_PROFILE` | Temporary keychain profile name used by the release workflow. |

The app uses:

| Setting | Value |
|---|---|
| Bundle ID | `com.adhishthite.MenuStat` |
| Team ID | GitHub Actions variable `APPLE_TEAM_ID` |
| Signing identity | GitHub Actions variable `DEVELOPER_ID_SIGNING_IDENTITY` |
| Notary profile name | GitHub Actions variable `NOTARY_PROFILE` |

## Export the Certificate

On the Mac that has the Developer ID certificate:

1. Open **Keychain Access**.
2. Find the Developer ID Application certificate for the configured Apple team.
3. Expand it and select both the certificate and private key.
4. Export as `developer-id.p12`.
5. Choose a strong export password.

Encode it for GitHub:

```bash
base64 -i developer-id.p12 | pbcopy
```

Paste that value into `DEVELOPER_ID_CERTIFICATE_BASE64`.

## Cut a Release

Use a tag:

```bash
git checkout main
git pull --ff-only
git tag vX.Y.Z
git push origin vX.Y.Z
```

Or run the **Release** workflow manually with:

```text
version: X.Y.Z
build_number: optional
```

## Verify a Release

After the workflow completes, download the versioned assets and check their digests.

```bash
version=X.Y.Z
check_dir="$(mktemp -d)"
gh release view "v$version" --json assets,url,isDraft,isPrerelease
gh release download "v$version" --dir "$check_dir"
(
  cd "$check_dir"
  shasum -a 256 -c "MenuStat-$version-SHA256SUMS.txt"
  spctl --assess --type open --context context:primary-signature --verbose "MenuStat-$version.dmg"
  mkdir cli
  tar -xzf "menustat-$version-macos-arm64.tar.gz" -C cli
  codesign --verify --strict --verbose=2 cli/menustat
  cli/menustat snapshot --json --instant
)
```

The versioned tarball and stable CLI zip contain the same signed `menustat`
binary. The zip is submitted to the Apple notary service. The tarball provides a
versioned archive for scripts and package consumers.
