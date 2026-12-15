# Rules for contributors and agents

## Truthfulness
- Label findings as VERIFIED, INFERRED or UNKNOWN (see docs/research.md). Never upgrade a label without new evidence.
- Do not claim that registration or app compatibility works until it has been demonstrated on real hardware and the official app shows channels.
- Record failed approaches in docs/research.md §5.

## Safety with hardware
- Before using a tuner, check `/tunerN/lockkey` (must be `none`) and `/tunerN/status` (it should not be streaming). Ask the user before taking over a busy tuner.
- No firmware upgrades, restarts or config writes without explicit user approval.

## Network and privacy
- Every request to `api.hdhomerun.com` that **writes** data (`/device/sync`) requires explicit user approval, and the exact payload must be shown first.
- Treat `DeviceAuth` as a secret. Redact it in logs, docs, fixtures and diagnostic exports.
- No telemetry or analytics, and no personal data in requests.

## Interoperability ethics
- Static analysis of the official installer is fine. Do not execute Windows binaries, bypass authentication, or commit or redistribute SiliconDust binaries or extracted files.

## Architecture
- Keep hardware I/O, scan parsing, registration and UI in separate modules.
- Prototype with `hdhomerun_config`. The finished app should link libhdhomerun directly.
- Avoid third-party dependencies beyond libhdhomerun.
- The parser must have unit tests driven by `tests/fixtures/`.
- No SwiftUI work until registration is verified (ROADMAP Phase 2 gate).
