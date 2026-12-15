# Protocol reference

The status labels (VERIFIED, INFERRED, UNKNOWN) are defined in [research.md](research.md).

## 1. Local device (LAN)

### 1.1 Discovery (VERIFIED)
- libhdhomerun UDP discovery on port 65001, e.g. `hdhomerun_config discover`.
- The first attempt sometimes reports "No devices found", so retry discovery a few times before giving up.

### 1.2 Control protocol (VERIFIED on HDHR3-US, fw 20261212)

| Key | Example value |
|-----|---------------|
| `/sys/model` | `hdhomerun3_atsc` |
| `/sys/hwmodel` | `HDHR3-US` |
| `/sys/version` | `20261212` |
| `/sys/features` | channelmaps `us-bcast us-cable us-hrc us-irc kr-bcast kr-cable`; modulation `8vsb qam256 qam64` |
| `/tunerN/status` | `ch=none lock=none ss=0 snq=0 seq=0 bps=0 pps=0` |
| `/tunerN/channelmap` | `us-bcast` |
| `/tunerN/lockkey` | `none`. Any other value means the tuner is locked by another client: do not scan. |

### 1.3 HTTP (VERIFIED)

`GET http://<ip>/discover.json`:

```json
{"FriendlyName":"HDHomeRun DUAL","ModelNumber":"HDHR3-US","Legacy":1,
 "FirmwareName":"hdhomerun3_atsc","FirmwareVersion":"20261212",
 "DeviceID":"1234ABCD","DeviceAuth":"<redacted>","TunerCount":2,
 "BaseURL":"http://192.0.2.10:80",
 "LineupURL":"https://api.hdhomerun.com/api/lineup?DeviceAuth=<redacted>"}
```

`DeviceAuth` must be treated as a secret. Never log it unredacted or commit it.

## 2. Scan output format (VERIFIED)

```
SCANNING: 599000000 (us-bcast:35)
LOCK: 8vsb (ss=85 snq=77 seq=100)
TSID: 0x0ABC
PROGRAM 1: 9.1 Alpha
PROGRAM 4: 65.4 Shop4.
```

- `LOCK: none (ss=…)` means no signal; skip that frequency.
- Program lines can carry suffixes such as `(no data)`, `(encrypted)` or `(control)`. Exclude these from the lineup (INFERRED from libhdhomerun source).

## 3. Cloud lineup

### 3.1 Read: what the official app fetches (VERIFIED)

```
GET https://api.hdhomerun.com/api/lineup?DeviceAuth=<DeviceAuth>
→ 200 application/json
```

Before registration the body is `null`. After registration it is an array (VERIFIED 2026-12-14):

```json
[{"GuideNumber":"2.1","GuideName":"Alpha","URL":"hdhomerun://1234ABCD/ch527000000-6"}, ...]
```

`URL` = `hdhomerun://<DeviceID>/ch<Frequency>-<ProgramNumber>`.

### 3.2 Write: registration, as performed by HDHomeRun Setup for Windows

```
POST https://api.hdhomerun.com/device/sync?LegacyChannelScan=1&DeviceAuth=<DeviceAuth>
Body: UTF-8 JSON, compact, built by string concatenation
```

| Aspect | Value | Status |
|--------|-------|--------|
| URL | as above | VERIFIED (literal in binary) |
| Method | POST | VERIFIED (accepted from macOS) |
| Content-Type | Windows: probably none. `application/json` is accepted. | VERIFIED (JSON accepted) |
| Auth | `DeviceAuth` query parameter only | VERIFIED |
| Response | `HTTP 200`, `application/json`, body `null` on success | VERIFIED |

Body (the format strings are VERIFIED from the binary; the assembled form below was accepted by the server):

```json
{"DeviceID":"1234ABCD","Lineup":[
  {"VctNumber":"9.1","VctName":"Alpha","TransportStreamID":2748,"Modulation":"8vsb","Frequency":599000000,"ProgramNumber":1},
  {"VctNumber":"9.2","VctName":"Beta","TransportStreamID":2748,"Modulation":"8vsb","Frequency":599000000,"ProgramNumber":2}
]}
```

| Field | Type | Source | Notes |
|-------|------|--------|-------|
| `DeviceID` | string, 8 uppercase hex digits | `{0:X8}` | |
| `VctNumber` | string | virtual channel, e.g. `9.1` | |
| `VctName` | string | station name from PSIP | JSON escaping needed. The Windows app does none visibly (UNKNOWN). |
| `TransportStreamID` | integer | `TSID: 0x0ABC` → 2748 | optional fragment |
| `OriginalNetworkID` | integer | DVB only | omit for ATSC |
| `Modulation` | string | `8vsb`, `qam256`, … | value from the `LOCK:` line |
| `Frequency` | integer, Hz | `SCANNING:` line | |
| `ProgramNumber` | integer (unquoted) | `PROGRAM n:` | |

The physical channel number and signal metrics are **not** sent. Keep them locally for display and diagnostics only.

## 4. Privacy and consent rules for implementers

- Uploading sends only the device's own `DeviceAuth`, its Device ID and the station list. Do not add a user identity, location or telemetry.
- Show the exact payload to the user and require explicit confirmation before every POST.
- Re-read `discover.json` immediately before the POST, because `DeviceAuth` may rotate (UNKNOWN).
