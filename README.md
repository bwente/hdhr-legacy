# HDHomeRun Legacy Setup for macOS

An open source, native macOS utility for legacy HDHomeRun tuners (HDHR-US, HDHR3-US "DUAL", and others). It discovers, scans and registers the channel lineup so the official HDHomeRun app can use these tuners. Windows is not required.

> **Status: registration from macOS has been demonstrated on real hardware (2026-12-14).**
> On an HDHR3-US, `hdhr-legacy` scanned 69 channels and registered them with SiliconDust using the same mechanism as the Windows setup utility. The cloud lineup went from empty to 69 channels, and the official HDHomeRun app recognized them. See [docs/research.md §6](docs/research.md). This has been tested on one device; a factory-reset end-to-end run is still to do. The SwiftUI app (Phase 3) has not been built yet.

## Background

Legacy tuners keep no channel lineup on the device. The official app reads their lineup from SiliconDust's cloud (`api.hdhomerun.com/api/lineup?DeviceAuth=…`). That lineup is populated only when HDHomeRun Setup for Windows scans and uploads it. This project aims to perform that same scan and upload natively on macOS.

## Command-line tool

Install with Homebrew:

```bash
brew install bwente/tap/hdhr-legacy
```

Recent Homebrew versions may ask you to trust the tap first: `brew trust bwente/tap`.

Or build from source:

```bash
brew install libhdhomerun
swift build -c release
.build/release/hdhr-legacy help
```

Typical workflow:

```bash
hdhr-legacy discover                                   # find tuners
hdhr-legacy info 1234ABCD                              # model, firmware, tuner availability
hdhr-legacy scan 1234ABCD --source antenna --raw scan.txt   # writes lineup-1234ABCD.json
hdhr-legacy review lineup-1234ABCD.json                # tick the channels to register
hdhr-legacy register 1234ABCD --lineup lineup-1234ABCD.json --exclude 65.4 --dry-run
hdhr-legacy register 1234ABCD --lineup lineup-1234ABCD.json   # asks you to type REGISTER
hdhr-legacy verify 1234ABCD                            # what the official app will see
```

- `scan` picks an idle tuner and refuses a busy one unless `--force` is passed. Ctrl-C stops the scan cleanly and releases the tuner.
- `review` opens an interactive checklist: arrow keys or `j`/`k` to move, space to toggle, `a`/`n` for all or none, `s` to save, `q` to quit. Channels can also be left out with `--exclude` or by setting `"enabled": false` in the lineup file.
- `parse` and `payload` work offline on saved scan transcripts.
- `-v` logs every `hdhomerun_config` command and reply.

Run the unit tests with `swift test`.

## Code layout

| Module | Responsibility |
|--------|----------------|
| `HDHRScan` | Scan output parser, channel models, lineup file (pure, no I/O) |
| `HDHRDevice` | Hardware communication (`hdhomerun_config` for now, device HTTP) |
| `HDHRRegistration` | Registration payload builder, SiliconDust client, redaction |
| `hdhr-legacy` | Command-line presentation |

## Documentation

- [docs/research.md](docs/research.md): verified findings, inferences, blockers and dead ends
- [docs/protocol.md](docs/protocol.md): device, scan and cloud protocol reference
- [docs/hardware.md](docs/hardware.md): test hardware notes
- [docs/distribution.md](docs/distribution.md): Homebrew formula and release steps
- [ROADMAP.md](ROADMAP.md): phases and next steps
- [AGENTS.md](AGENTS.md): rules for contributors and AI agents

## Development requirements

- macOS on Apple Silicon, Xcode / Swift toolchain
- `brew install libhdhomerun`, which provides `hdhomerun_config` for prototyping

## Privacy

There is no telemetry. The only data sent off your network is the lineup upload to SiliconDust: the device's own ID and auth token plus the station list. It is sent only after you explicitly approve it.

## License

GNU Lesser General Public License v2.1 or later (`LGPL-2.1-or-later`), the same as libhdhomerun. See [LICENSE](LICENSE).

## Legal

This is an independent interoperability project, not affiliated with Silicondust USA Inc. HDHomeRun is a trademark of Silicondust USA Inc. No SiliconDust binaries are redistributed.
