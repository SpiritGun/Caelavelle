# Acceptance checklist

> **Dream Worlds update.** Where this file disagrees with the list below, the list wins.
> - Entrance: SLEEP and one breathing sound wave, which opens the Sounds room (18 tracks). No other controls.
> - Journey: release or hold thoughts, 10 to 1 in stardust, three phrases, then one of six worlds (never the same twice in a row).
> - Breathing: two guided breaths. The night ends with two gentle exhales or taps; the lamp goes out last.
> - No microphone. The light follows each exhale by itself after ten seconds, and a tap anywhere lets it go sooner.
> - Morning opens only from the 8:00 AM notification. Its text never contains a thought.
> - Thoughts: three of 220 are dealt each night (`Nightly`, new at 5 AM) in new places. The orb adds a thought. Tap releases, a full ring (0.9 seconds) saves. A thought that cannot be stored stays.
> - Empty sky: every star finishes its fall, then the strands draw the orb to the middle and it becomes the 10 (`Dissolve`). About 15 seconds. The countdown keeps its own slower speed.
> - Music: `Caelavelle/Music`. Veil of Night at the title, Somewhere Safe by default for the journey. The older journey track is retired.
> - Countdown: each number approaches for 4 seconds at the speed of the phrases, then half a second of quiet. 45 seconds in all, so later times in this file are 15 seconds later in the app.
> - Sound: Veil of Night starts by itself at the title. The app's own volume begins at 25% and remembers changes made in the Sounds room.
> - One scheme, one build, no external packages, no web view.

Record the build, simulator or device, OS, pass/fail and remaining gaps. Use a debug-only clock to sample each boundary, plus at least one real-time run. Never label a simulation as a physical-device test.

## Simulator and unit checks

- [ ] Clean build of shared scheme. Launch offline. No permission prompts or network dependency.
- [ ] Check a small iPhone and a large iPhone with a sensor housing. Text remains sharp, centered and visible with the keyboard. Test larger text and VoiceOver actions.
- [ ] Tap SLEEP, release after 0.64 seconds, hold past 0.65 seconds, cancel and rapidly repeat. Each interaction takes one path.
- [ ] Add via Return and button. Test whitespace, emoji, long words, eight occupied slots and immediate slot reuse. Type a private draft and confirm it is never persisted.
- [ ] Tap a star, save another by holding 0.68 seconds, and interrupt another hold. Confirm a hold never also releases a star. Relaunch, review saved thoughts, clear and relaunch again. No thought text in logs.
- [ ] Last star starts only one transition. At 0, 3, 27 and 30 seconds expect 10, 9, 1 and 0 respectively. Check alignment halfway through each pass.
- [ ] At 50, 55, 60 and 65 seconds expect INHALE, EXHALE, INHALE, EXHALE. At 68, 81, 86 and 145 seconds expect no words. At 163 seconds expect full black and no running graphics loop.
- [ ] Compare the neutral eyelid, rising blanket, lamp and Z particles with Frames/t71.png. Reduce Motion eliminates fast depth movement.
- [ ] Tap black to return, start a second and third session without restarting the app. Test 3 AM Rescue separately through 90 seconds of visuals and 180 seconds of audio.
- [ ] Release build has no skip buttons, debug text, HTML, reference frames or unused audio.

## Physical iPhone checks before release

- [ ] Listen for clicks at transitions and loops, watch the breath-to-audio sync and test mute, lock, unlock, interruption and headphone removal. Verify silence after every timer and on manual exit.
- [ ] Backgrounding never unexpectedly restarts a session. Verify no automatic brightening or flash on wake.
- [ ] Profile an entire session with Instruments. Check frame pacing, CPU/GPU at black, peak memory and repeated-session memory growth. Check Low Power Mode and battery use.
- [ ] Verify deployment target, app identifier, signing, icon, local storage protection, backup behavior, privacy declarations and rights to distribute both recordings. Do not upload without approval.
