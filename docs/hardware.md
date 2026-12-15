# Test hardware

| Property | Value |
|----------|-------|
| Product | HDHomeRun DUAL |
| Hardware model | HDHR3-US (`/sys/hwmodel`) |
| Firmware name | `hdhomerun3_atsc` |
| Firmware version | 20261212 (matches the firmware bundled in the 2026-12-13 Windows installer) |
| Device ID | (private; examples in this repo use `1234ABCD`) |
| IP | DHCP on the local LAN |
| Tuners | 2 (`tuner0`, `tuner1`) |
| Ethernet | 100 Mb full duplex (`/sys/debug`: `eth: link=100f`) |
| Source | Digital OTA antenna, US market, `us-bcast` channel map |
| `discover.json` | `"Legacy":1`; LineupURL points to api.hdhomerun.com |
| Local lineup endpoints | none (404) |

## Observations

- 2026-12-14: Discovery failed on the first attempt and succeeded on retries. Control commands succeeded throughout.
- 2026-12-14: Both tuners were idle (`ch=none`, `lockkey=none`) before scanning.
- 2026-12-14: The cloud lineup for this device returned `null`, which matches the official app showing no channels.
- 2026-12-14: Full `scan /tuner0` (us-bcast) found 13 locked 8VSB frequencies and 68 programs, all with seq=100. No program lines were flagged as encrypted, control or no data. An anonymized copy (station names, virtual channels, TSIDs and RF assignments remapped) is `tests/fixtures/scan-sample-hdhr3.txt`.
- 2026-12-14: A second scan through `hdhr-legacy scan` on tuner1 found 69 programs on 13 locked frequencies. It matched the first scan except one marginal low-VHF frequency: one run gave no PSIP, another gave one program with seq=0, a third seq=100 at snq=34. Expect low-VHF results to vary between scans.
- 2026-12-14: Both tuners returned to `ch=none` after CLI scans and after a Ctrl-C cancellation.
- Earlier user testing: `scan /tuner0` finds many local stations, with several at snq=100 and seq=100.

## Safety notes

- Check `/tunerN/lockkey` and `/tunerN/status` before scanning. A tuner with a lock key or an active `ch=` may be in use by another app.
- Never use `set /sys/restart` or upgrade firmware without explicit user approval.
