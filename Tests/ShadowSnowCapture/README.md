# Shadow snow: visual regression

The standalone UIKit app compiles the production `ShadowSnowView.swift` and
`ShadowSnowIntensity.swift`, without Telegram login or the full Telegram build.
Expected: visible flakes from the first rendered frame, varying positions over time,
positive density in power-saving, clean transparent background, no blocked touches,
no flakes when detached. The pure Swift policy suite separately verifies background,
lock, settings disabled, Reduce Motion and intensity/size math.

On macOS, use a dedicated booted simulator (not a user's active Telegram simulator).
Install Pillow in the Python environment, then:

```sh
SIM=<disposable-booted-uuid> OUT=/tmp/shadow-snow-capture bash Tests/ShadowSnowCapture/capture.sh
```

The script installs only the standalone harness bundle ID and removes it afterward.
The diagnostics workflow preserves screenshots, motion recordings, recording logs and manifest checks.
Individual simulator calls are bounded. The recorder receives SIGINT from foreground
Python and must finalize within 12 seconds. The owned process group must exit,
and the output must contain complete finite MP4 boxes (file type, media and movie
track); this is a structural check, not a decoder test. A stuck or malformed
recording is a failure even after a successful signal exit. Remaining pixel
comparisons are attempted, then the job reports failure.
The full Telegram runtime and its IPA workflow are unchanged.
Visually inspect the recorded frames in both themes. This is not a full Telegram UI
or physical-device test: separately verify account switching, lock overlay, opening
chats, settings, sheets, rotation, and the actual updated app on iPhone.
