# Caelavelle · Claude Code handoff

Unzip this folder on the Mac. Open the Caelavelle folder in Claude Code with access to Xcode. Paste the block below. Keep Audio and Reference alongside CLAUDE.md. The HTML also runs standalone in a desktop browser.

## Paste into Claude Code

> Build Caelavelle as a native Swift iPhone app. First read CLAUDE.md, JOURNEY.md and QA.md in this folder. Inspect Reference/journey-readable.txt and the reference frames. Run Reference/sleep-journey.html in a browser if available. The HTML is the final visual and interaction reference. Preserve the creative direction and timings. Keep the references and original audio files intact. Do not ship a web view.
>
> Start work now on Phase 1 only. Inspect the repository and installed Apple toolchain, then create or integrate a buildable iPhone target, implement the cinematic SLEEP entrance, and demonstrate tap versus hold with temporary debug feedback. Use native SwiftUI and SpriteKit. Match the typography, ray movement, depth and darkness. Implement the fallback if custom shader work is deferred. Build and run on an available iPhone simulator, capture a portrait screenshot and short recording if possible, and report actual tests, changed files and any differences from the reference. If Xcode is unavailable, prepare the source and project files you can and state precisely what remains unverified. Do not claim a successful run without one. Stop for my visual review before Phase 2. Do not publish, sign in, upload or change team settings.

## Continue after approving a phase

> I approve the current phase. Implement the next phase in CLAUDE.md, preserve prior behavior, run the relevant regressions from QA.md and stop for visual review.

## What is included

- CLAUDE.md contains the native build plan and scope.
- JOURNEY.md specifies the animation, gestures, sound and timing.
- QA.md contains manual checks and repeatable test cases.
- Reference/sleep-journey.html is the complete playable prototype with compact embedded audio.
- Reference/journey-readable.txt preserves the HTML, CSS and JavaScript line numbering without the large audio payloads. Read this for implementation.
- Reference/Frames contains illustrative portrait Canvas renders. The HTML wins if frames differ. These are simulated reference frames, not screenshots of an iPhone build.
- Audio contains the two selected stereo tracks. Only the approved tracks belong in the app.
- SHA256SUMS lists file hashes. Run shasum -a 256 -c SHA256SUMS inside the extracted folder to verify.

This is a handoff kit. The native app, production icon, signing, store listing and device validation are future work.
