# Caelavelle · native iPhone implementation

> **Celestial Mist.** Where this file disagrees with the list below, the list wins.
> - Moon: a crescent, a closed eye and a diamond among streaming stars. Tap the diamond to begin, hold it for 3 AM Rescue. The sound wave below opens the Sounds room (18 tracks). No other controls.
> - Changes of scene are hidden: violet between the moon and the thoughts (`Crossing`), purple-white mist before the title (`Mist`).
> - Thoughts: a breathing white figure in front of three skies that blend every 20 seconds (`SkyPainting`). Three of 220 thoughts are dealt each night (`Nightly`, new at 5 AM), each under a small tangled knot. "Add ✧" adds one. Tap releases, a full ring (0.9 seconds) saves. A thought that cannot be stored stays.
> - After the last thought: "Into the stillness…", mist, *Falling into Sleep* against the light, then its stardust gathers in a breathing circle that lets go of the 10 (`Title`). About 45 seconds.
> - Countdown: 10 to 1, six seconds each, at a steady speed that never rushes. The countdown begins at zero and ends at 60 seconds; phrases, world and breathing follow.
> - Phrases: The night is here. Away from the rush. Rest gently. Then one of six worlds, never the same twice in a row, and two guided breaths.
> - Ending: the light follows each of two exhales by itself after ten seconds, and a tap anywhere lets it go sooner. The lamp goes out last. No microphone.
> - Music: `Caelavelle/Music`. Veil of Night starts by itself at the moon and plays without a break until the 10. The journey track (Somewhere Safe unless another is chosen) starts there, or at once in Rescue. The app's own volume begins at 25%.
> - Morning opens only from the 8:00 AM notification. Its text never contains a thought. Notifications are the only permission, asked the first time a thought is saved.
> - One scheme, one build, no external packages, no web view. The lettering is Cormorant, under the license in `Caelavelle/OFL.txt`.

The goal is a quiet bedtime ritual for people with thoughts still running through their minds. The emotional sequence is release, descent, rest. Keep controls sparse and the pace unhurried. Build the experience from Reference/sleep-journey.html. Read JOURNEY.md and QA.md before coding. Preserve user edits and follow the user's latest explicit decisions.

## Proposed project defaults

- Product Caelavelle. Proposed bundle ID com.xordia.caelavelle. iPhone only, portrait, iOS 17 minimum. Confirm name, identifier, team and commercial audio rights before distribution. Leave signing and pricing to the owner.
- Swift, SwiftUI, SpriteKit and AVFAudio. Use a small Metal shader only where it visibly improves the light rays. No external packages required. No WebView, HTML runtime, remote service, AI inference, account, ads, analytics, microphone, notifications or HealthKit. No paywall or StoreKit code for an upfront paid download.
- If the directory is empty of native code, create Caelavelle.xcodeproj with a shared Caelavelle scheme, a Caelavelle source folder and a small test target. Otherwise integrate with the existing compatible project. Use a single source of truth for the session. Prefer a few cohesive files. Avoid extra package managers, generated build output in the repository and duplicate targets.
- Reference and documentation files stay outside target membership. Bundle only one copy of each approved music track. No other soundtracks, third-party website assets or copied site code.

## Architecture

Use SwiftUI for the text input, controls, accessibility and morning sheet. Keep a stable SpriteView scene alive through transitions. Use a shared monotonic timeline with injectable elapsed time, explicit states, and cancellable transitions. Suggested states are entrance, entering, thoughts, finalTrail, countdown, afterglow, arrival, breathing, fading, dark, waking and rescue. Morning is an overlay. Handle reentry without duplicated render loops, audio nodes or callbacks. Use normalized coordinates. Keep the hero centered independently of the keyboard.

Batch faint background particles. Precompute seeded point clouds into transparent layers for the environment, bed, blanket and Z glyphs. Animate layer scale, parallax, opacity and gentle rotation. Reserve live particles for nearby motes and individual star trails. Use elapsed time instead of per-frame motion increments. Maintain the reference's soft gold highlights and black levels. Avoid glaring additive blends, large bloom flashes and shaking text. Profile before adding complexity.

Treat 30 fps for calm scenes and 60 for interaction as targets to measure. Stop visual rendering at black and on backgrounding. Keep only active audio work. Allow normal device locking after the visual sequence. Restore any idle timer setting on every exit. Never change system brightness. Respect Reduce Motion, safe areas, VoiceOver, Dynamic Type for controls and silent user choices. Offer accessible actions for hold gestures. Keep feedback visual by default.

## Work in eight reviewable phases

Complete only the requested phase. Each should build independently. Supply a screenshot or short clip where possible, identify any temporary behavior, and wait for approval before the next phase.

1. Entrance. Create the project, timeline foundation and entrance. Reproduce the centered SLEEP mask, moving light rays, near-black space, subtle stars and fine horizontal waves. Show no preview controls in release. Test distinct tap and hold events in Debug.
2. Passage. Smooth camera movement into a continuous star field, faint particles approaching from several directions, no cuts or intense warp. Establish thought positions.
3. Thought stars. Implement keyboard, add, float, tap to release, hold to save, morning review and clearing. Save only intentional holds. Include local persistence tests.
4. Descent. Implement the last trail, ten precisely timed straight passes, distant zero and afterglow, with a testable clock.
5. Rest. Build the stardust bed, neutral sleeper, breathing blanket, Z trail, lamp, cue timing, darkness and wake. One destination only.
6. Audio. Integrate the two provided masters, off and timed playback, smooth crossfades, looping, shared breath envelope, locking and interruption handling.
7. Rescue. Finish the entrance hold, 90-second quiet path, fade and return. Verify it cannot also trigger normal entry.
8. Polish. Test accessibility, memory, energy, rotation restrictions, local privacy and release configuration. Produce a TestFlight readiness report. Upload only on explicit instruction.

## Decisions that still need owner review

The HTML has hidden sound and keyboard shortcuts. Keep the first-launch sound default off for normal sessions. Propose an accessible sound affordance before changing the entrance layout. The prototype starts audio automatically on the rescue shortcut. Treat that as a prototype behavior to confirm before shipping, and honor explicit mute. The timer normally starts with track playback. Clarify any alternative timer policy before changing it. No new features or motivational text.
