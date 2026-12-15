# Distribution: Homebrew

`hdhr-legacy` ships as a Homebrew formula from a personal tap. The formula template is
[packaging/homebrew/hdhr-legacy.rb](../packaging/homebrew/hdhr-legacy.rb). It builds from source with
SwiftPM and pulls in `libhdhomerun`, which provides `hdhomerun_config`, as a dependency.

## End-user install

```bash
brew install bwente/tap/hdhr-legacy
hdhr-legacy discover
```

Homebrew 7 refuses to load formulas from a tap it does not trust ("Refusing to load formula … from untrusted tap"). If that appears, run `brew trust bwente/tap` and retry.

## Publishing a release

Prerequisites, all one-time decisions for the maintainer:

1. ~~Choose a license~~ Done: `LGPL-2.1-or-later` (matches libhdhomerun). `LICENSE` is in the repo and the formula has the `license` line.
2. ~~Create the GitHub repository~~ Done: https://github.com/bwente/hdhr-legacy
3. ~~Create the tap repository~~ Done: https://github.com/bwente/homebrew-tap

For each release:

```bash
# 1. Bump CLI.version in Sources/hdhr-legacy/CLI.swift, commit, then tag
git tag v0.1.0 && git push origin v0.1.0

# 2. Hash the tarball GitHub generates for the tag
curl -sL https://github.com/bwente/hdhr-legacy/archive/refs/tags/v0.1.0.tar.gz | shasum -a 256

# 3. Copy packaging/homebrew/hdhr-legacy.rb to homebrew-tap/Formula/hdhr-legacy.rb,
#    fill in the sha256, commit and push the tap.

# 4. Check it
brew install --build-from-source bwente/tap/hdhr-legacy
brew test hdhr-legacy
brew audit --strict --online bwente/tap/hdhr-legacy
```

## What the formula does

- **Build:** `swift build --disable-sandbox -c release --product hdhr-legacy`. SwiftPM's sandbox cannot nest inside Homebrew's.
- **Requirements:** Xcode 16 or later at build time. The result links only to system frameworks.
- **Runtime:** `hdhomerun_config` from the `libhdhomerun` dependency. The CLI uses `$HDHOMERUN_CONFIG` if set, otherwise looks in `/opt/homebrew/bin`, `/usr/local/bin` and `PATH`.
- **`brew test`:** offline only. It checks `--version`, parses a five-line scan transcript, and checks the exact registration payload. It never touches a tuner or the network.

## Verification status (2026-12-14, updated the same night)

| Check | Result |
|-------|--------|
| Formula's build command on a clean source tarball | ✅ release build OK; binary links only system libraries |
| Formula's test steps (version, parse, payload) | ✅ pass |
| `brew style` on the formula installed in a tap | ✅ clean |
| v0.1.0 release tarball (sha256 `1caab349…89ed`, stable across downloads) builds and passes the formula test steps | ✅ |
| `brew tap bwente/tap` from GitHub | ✅ |
| `brew install --build-from-source bwente/tap/hdhr-legacy` (after `brew trust bwente/tap`) | ✅ built in 13 s (Command Line Tools 27.3, Xcode 27.2, macOS 27.0.1) |
| `brew test` | ✅ exit 0 |
| `brew audit --strict --online` and `brew audit --new` | ✅ exit 0, no findings |
| Installed binary against real hardware (`discover`, `status`, `verify`) | ✅ |

Homebrew prints a "Tier 3 configuration" / "building from source is not supported" notice on macOS 27. That is Homebrew's general support-tier warning for the new OS, not a problem with this formula.
