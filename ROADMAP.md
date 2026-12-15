# Roadmap

## Phase 1: Research ✅ (2026-12-14)
- [x] Download and statically unpack the Windows installer (Advanced Installer SFX → MSI and CAB)
- [x] Identify the registration component (`hdhomerun_setup.exe`, `ChannelsUploadLegacyChannelList`)
- [x] Identify the endpoint and payload format (`POST api.hdhomerun.com/device/sync?LegacyChannelScan=1&DeviceAuth=…`)
- [x] Confirm the root cause on hardware: the cloud lineup is `null`
- [ ] Optional: confirm the HTTP method and headers at IL level (needs ILSpy and the .NET SDK)

## Phase 2: Command line proof of concept ✅ (2026-12-14)
- [x] Swift package: `HDHRScan`, `HDHRDevice`, `HDHRRegistration`, `hdhr-legacy` CLI
- [x] Scan parser and unit tests against `tests/fixtures/` (36 tests)
- [x] Commands: `discover`, `info`, `status`, `scan`, `parse`, `list`, `payload`, `register`, `verify`
- [x] Busy-tuner protection, clean Ctrl-C cancellation, tuner reset after scan (tested on hardware)
- [x] `register` with mandatory typed confirmation, dry run, redacted request/response record
- [x] Request verified byte for byte against a local capture listener (nothing sent to SiliconDust)
- [x] **Gate:** a single approved test POST to `/device/sync` returned HTTP 200 (docs/research.md §6)
- [x] **Gate:** `GET /api/lineup` returns 69 entries for the device
- [x] **Gate:** the official HDHomeRun app on macOS recognizes the channels (user-confirmed)
- [x] Re-registration replaces the cloud lineup; excluded channels disappear (VERIFIED, research.md §6.1)
- [ ] Factory-reset end-to-end test (the project's success criterion)

## Channel selection
- [x] `hdhr-legacy review`: interactive terminal checklist (tested through a pseudo-terminal; 6 model tests)
- [x] Re-registration with fewer channels drops the excluded ones (69 → 33, VERIFIED)
- [x] `register` falls back to the tuner address saved at scan time (or `--ip`) when broadcast discovery gets no reply

## Distribution: Homebrew (current focus)
- [x] `hdhr-legacy --version`
- [x] Formula template `packaging/homebrew/hdhr-legacy.rb`; its build and test steps verified on a clean tarball
- [x] License: LGPL-2.1-or-later
- [x] GitHub repo: https://github.com/bwente/hdhr-legacy
- [x] Tap published: https://github.com/bwente/homebrew-tap
- [x] v0.1.0 tagged; formula sha256 filled in
- [x] v0.2.0: adds `hdhr-legacy review`
- [x] v0.2.1: versioned User-Agent; `register` IP fallback (`--ip`)
- [x] Full `brew install` / `brew test` / `brew audit --strict --online` / `brew audit --new` from the published tap: all pass

## Phase 3: SwiftUI application (deferred; build only if non-technical users need it)
- Workflow: Discover → Scan → Review → Register
- Replace `hdhomerun_config` with direct libhdhomerun linking
- Diagnostics, JSON export, accessibility, light and dark appearance

## Fallback (only if Phase 2 registration fails)
- Local compatibility service that exposes the legacy tuner through a modern `discover.json` / `lineup.json` interface. This is a separate architecture, not a dependency of the main design.
