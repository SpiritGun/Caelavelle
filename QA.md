# Acceptance checklist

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
