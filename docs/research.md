# Phase 1 research log

Last updated: 2026-12-14. Test device: HDHR3-US, firmware `20261212`. Device-specific identifiers are kept out of this repository; examples use `1234ABCD`.

Every finding below is labeled:

- **VERIFIED**: observed directly against the hardware, the live API, or the extracted binaries.
- **INFERRED**: a strong conclusion from static evidence that has not yet been exercised end to end.
- **UNKNOWN**: open question.

---

## 1. Why the official app shows no channels

| # | Finding | Status |
|---|---------|--------|
| 1.1 | The device serves `http://<ip>/discover.json` containing `"Legacy":1`, a `DeviceAuth` token, and `"LineupURL":"https://api.hdhomerun.com/api/lineup?DeviceAuth=<token>"`. | VERIFIED |
| 1.2 | The device has **no** local lineup. `/lineup.json`, `/lineup.xml` and `/lineup_status.json` all return HTTP 404. | VERIFIED |
| 1.3 | `GET https://api.hdhomerun.com/api/lineup?DeviceAuth=<token>` currently returns HTTP 200 with body `null`. | VERIFIED |
| 1.4 | The official app therefore gets its lineup for legacy tuners from the SiliconDust cloud, keyed by `DeviceAuth`. A `null` cloud lineup means no channels in the app. | INFERRED (consistent with 1.1–1.3 and with the community proxy's description) |

**Conclusion:** "registration" means getting a lineup into SiliconDust's cloud for this device's `DeviceAuth`. Nothing is written to the tuner itself.

## 2. Windows installer analysis (static only, nothing executed)

Source: `https://download.silicondust.com/hdhomerun/hdhomerun_windows.exe`
SHA-256 `361d034b3c2c4372ff25256e990e66349ea56ee7f8c33414688124ab2fa1d4a1` (48,177,072 bytes, downloaded 2026-12-14).

### 2.1 Unpacking method (VERIFIED)

1. The EXE is an **Advanced Installer 24.1** bootstrapper (`ADVINSTSFX` footer).
2. The footer has a UTF-16 file table: name length, then size and absolute offset (u32 LE). It lists `hdhomerun_windows.msi`, `hdhomerun_windows.x64.msi`, `hdhomerun_windows1.cab` and `hdhomerun_windows.ini`.
3. The first 512 bytes of each embedded file are XOR'd with `0xFF`. Undoing the XOR gives a valid OLE/MSI and a Microsoft CAB.
4. `7zz x hdhomerun_windows1.cab` yields 70 files. `msiinfo export … File` maps CAB names to install names.

The extraction script was kept outside the repo. No proprietary binaries are committed or redistributed.

### 2.2 Relevant components (VERIFIED)

| File | Role |
|------|------|
| `hdhomerun_setup.exe` | C++/CLI (.NET mixed-mode) wizard: device detection, firmware upgrade, **channel scan and lineup upload**. PDB path `C:\silicondust\hdtv\host\output\x64\Release\hdhomerun_setup.pdb`. |
| `hdhomerun_config_gui.exe` | Tuner diagnostics GUI. No lineup upload strings found. |
| `hdhomerun_config.exe` | Same CLI as the open source libhdhomerun tool. |
| `hdhomerun3_atsc_firmware_20261212.bin` | Matches the firmware already running on the test device. |

### 2.3 Registration mechanism in `hdhomerun_setup.exe`

Evidence comes from method names in the metadata `#Strings` heap and from the `#US` (user string) heap, which holds string literals roughly in source order.

| # | Finding | Status |
|---|---------|--------|
| 2.3.1 | Methods `ChannelsUploadLegacyChannelList`, `ChannelsUploadChannelList` and `TChannelScanDevice::LineupFetch` exist. | VERIFIED |
| 2.3.2 | Endpoint literal: `https://api.hdhomerun.com/device/sync?LegacyChannelScan=1&DeviceAuth={0}` | VERIFIED |
| 2.3.3 | Body literals, in heap order: `{`, `"DeviceID":"{0:X8}"`, `,"Lineup":[`, `{"VctNumber":"{0}","VctName":"{1}"`, `,"TransportStreamID":{0:D}`, `,"OriginalNetworkID":{0:D}`, `,"Modulation":"{0}","Frequency":{1:D},"ProgramNumber":{2}`, `}`, `]}` | VERIFIED (literals); separators and conditional fields are INFERRED |
| 2.3.4 | Referenced framework members include `WebClient`, `UploadData`, `Encoding`, `get_UTF8` and `GetBytes`. `WebClient.UploadData(string, byte[])` defaults to **HTTP POST**. | VERIFIED (references); method INFERRED |
| 2.3.5 | No `Headers`, `ContentType` or `application/json` string was found. A Content-Type header is probably not set explicitly. | INFERRED |
| 2.3.6 | `TransportStreamID` and `OriginalNetworkID` are separate optional fragments. They are likely emitted only when known (ONID is a DVB concept, so it is unlikely for ATSC). | INFERRED |
| 2.3.7 | There is no per-channel "enabled" field. Excluding a channel probably means leaving it out of `Lineup`. | INFERRED |
| 2.3.8 | Authentication is only the `DeviceAuth` query parameter, which the device itself publishes on the LAN in `discover.json`. No account, API key or location field appears in the payload. | INFERRED |
| 2.3.9 | For **non-legacy** tuners, the setup app instead starts `/lineup/scan` on the device and reads `http://<ip>/lineup.xml?tuning`. This path does not apply to the HDHR3. | VERIFIED (strings); not applicable |
| 2.3.10 | Other cloud calls: `https://api.hdhomerun.com/api/account?DeviceAuth={0}` (DVR account check) and a firmware recall check on silicondust.com. Neither is needed for registration. | VERIFIED (strings) |

The full reconstructed format is in [protocol.md](protocol.md).

## 3. Public and community sources

| Source | Finding |
|--------|---------|
| SiliconDust, "Using the app with legacy hardware" (modified 2026-05-12) | Legacy models (HDHR-US, HDHR-EU, HDHR-T1-US, HDHR3-US, HDHR3-DT, HDHR3-EU) need an initial scan from the Windows HDHomeRun Setup utility before the app works. Legacy units cannot record with HDHomeRun DVR and do not work with Roku. The page does not document the API. |
| `pearmaster/hdhr-lineup-proxy` (Docker Hub, about 3 years old) | Confirms the lineup lives at `api.hdhomerun.com/api/lineup?DeviceAuth=…` and is "uploaded by the Windows app". It works by overriding `api.hdhomerun.com` in a client's hosts file (a man-in-the-middle approach) and serving its own scan. No source link or JSON schema was published. **This is not used by the preferred design.** |
| libhdhomerun (GitHub, Homebrew 20261212) | Provides discovery, get/set, scanning and channel maps. It has no cloud or lineup upload code. |

## 4. Technical blockers and open questions

| # | Question | Status |
|---|----------|--------|
| B1 | Does `POST /device/sync?LegacyChannelScan=1` accept a payload from a non-Windows client? | RESOLVED: yes (§6) |
| B2 | Exact response format and success indicator of `/device/sync`. | RESOLVED: HTTP 200 with body `null` (§6) |
| B3 | Does the server require a specific User-Agent or Content-Type? | RESOLVED: not required; `application/json` and our own User-Agent are accepted (§6) |
| B4 | Is `DeviceAuth` stable, or does it rotate? Modern devices rotate theirs. | UNKNOWN. Always re-read `discover.json` immediately before upload. |
| B5 | `VctName` encoding: are trailing dots or padding (e.g. `Shop4.`) trimmed by the setup app? | UNKNOWN. Send exactly what the device reports. |
| B6 | Does the cloud geo-check the source IP against the lineup? | UNKNOWN |
| B7 | After a successful upload, how long until `/api/lineup` returns data, and does the app need a restart? | RESOLVED for the API: immediate (§6.3). App restart behavior not recorded. |

## 5. Phase 2 findings (2026-12-14)

| # | Finding | Status |
|---|---------|--------|
| 5.1 | The `hdhr-legacy` CLI discovers, scans (68 programs on 13 frequencies), exports and previews the registration request on the HDHR3-US. | VERIFIED |
| 5.2 | A local capture listener received exactly: `POST /device/sync?LegacyChannelScan=1&DeviceAuth=…`, `Content-Type: application/json`, `User-Agent: hdhr-legacy-setup/0.1 (macOS; open source)`, plus URLSession defaults (`Accept: */*`, `Accept-Language`, `Accept-Encoding: gzip, deflate`). The body matched the preview byte for byte. | VERIFIED (locally; not sent to SiliconDust) |
| 5.3 | We set `Content-Type: application/json` explicitly, because URLSession would otherwise add `application/x-www-form-urlencoded` to a POST body. The Windows client likely sends none. `--content-type none` is available to test the difference if the server rejects JSON. | Design choice |
| 5.4 | A finished `hdhomerun_config scan` leaves the tuner tuned to its last frequency (`ch=auto:57000000`) with no lock key and no target. "Tuned" alone therefore does not mean "in use". Busy = lock key held, target set, or bps > 0. The CLI resets the tuner to `ch=none` after its own scans, whether they finish or are cancelled. | VERIFIED |
| 5.5 | SIGINT to `hdhomerun_config scan` stops the scan and releases the lock key. No orphan process is left. | VERIFIED |
| 5.6a | libhdhomerun quirk: `hdhomerun_config … scan` **exits with status 1 even after a successful scan**, because `cmd_scan` returns 0 and `main()` maps `ret <= 0` to 1. Failures always print to stderr, so the CLI judges success by stderr, not the exit status. | VERIFIED (source and hardware) |
| 5.6 | `hdhomerun_config FFFFFFFF get …` addresses any single device (wildcard ID). | VERIFIED |
| 5.7 | Duplicate virtual channels received on two frequencies are not present in the test scan. The CLI keeps the strongest copy enabled; what the Windows tool does here is UNKNOWN. | Design choice |

## 6. First registration from macOS (2026-12-14, user-approved)

| # | Finding | Status |
|---|---------|--------|
| 6.1 | `POST https://api.hdhomerun.com/device/sync?LegacyChannelScan=1&DeviceAuth=…` with `Content-Type: application/json`, UTF-8 body of 69 channels (8,594 bytes), sent by `hdhr-legacy register` at 02:10:43 GMT. | VERIFIED |
| 6.2 | Response: `HTTP 200`, `Content-Type: application/json; charset=utf-8`, body `null`. A `null` body is the success response; it is not an error. | VERIFIED |
| 6.3 | Immediately afterwards `GET /api/lineup?DeviceAuth=…` returned 69 entries (previously `null`). No propagation delay was observed. | VERIFIED |
| 6.4 | Cloud lineup schema: an array of `{"GuideNumber":"2.1","GuideName":"Alpha","URL":"hdhomerun://1234ABCD/ch527000000-6"}`. `URL` = `hdhomerun://<DeviceID>/ch<Frequency>-<ProgramNumber>`. Anonymized fixture: `tests/fixtures/cloud-lineup-sample.json`. | VERIFIED |
| 6.5 | The official HDHomeRun app on macOS recognizes the registered channels (confirmed by the user). | VERIFIED (user-confirmed) |
| 6.6 | A Windows-free client, an honest User-Agent and a JSON Content-Type are all accepted. No account, location or extra metadata is required. This resolves blockers B1, B2, B3 and B7. | VERIFIED |

Still open: B4 (DeviceAuth rotation), B5 (name normalization), B6 (geo checks), whether a re-registration fully replaces the previous lineup, and whether excluded channels disappear on re-registration.

### 6.1 Re-registration with fewer channels (2026-12-14, user-approved)

- **VERIFIED:** A second `/device/sync` POST with a smaller lineup (33 of 69 channels, chosen with `hdhr-legacy review`) returned success, and `GET /api/lineup` afterwards returned exactly 33 entries. Re-registration **replaces** the cloud lineup; excluded channels are removed, not kept.
- **UNKNOWN:** How quickly the official app picks up the change (it may cache the lineup until restarted).

## 7. Unsuccessful or rejected approaches

- `hdhomerun_config … get /lineup/location` and `/lineup/scan` return `ERROR: unknown getset variable` on the HDHR3. The legacy firmware has no on-device lineup support.
- Device HTTP pages other than `/` and `/discover.json` return 404.
- The macOS `strings` tool has no UTF-16 mode, so a small Python extractor was used instead.
- No .NET decompiler (dotnet, ilspycmd, mono) is installed. IL-level confirmation of the HTTP method and headers is still pending; see ROADMAP.
