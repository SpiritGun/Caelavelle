# Experience specification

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

## Replay the reference

Open Reference/sleep-journey.html locally. Tap the center of SLEEP for the full journey. Tap outside it to toggle entrance sound or use M on desktop. Select a music duration on the thought screen. The preview button jumps directly to the star bed with sound. Hardware keyboard shortcuts outside the input are C for countdown, Z for zero, B for breathing, R for 78 seconds, L for 138, F for fade and D for darkness. Keep these and the preview button out of release builds.

## Entrance and thought field

Keep SLEEP uppercase and centered. Use the live WebGL or Canvas rendering as visual guidance. The title rays drift behind the letterforms. Preserve the soft amber, ivory, lavender and near-black palette. Avoid an extra heading, tutorial, onboarding or menu. Hide the status bar during immersion.

A short tap softly accelerates the viewer into the field. The three initial labels are “Tomorrow”, “Can I?” and “Less time”. They start appearing 2.38 seconds after entry, staggered by 0.13 seconds. Reveal the lower form near 3.54 seconds. Keep the central sky quiet. Text stays sharp while the stars drift.

- Copy “What’s on your mind?”, “Let it float”, “Tap to release · Hold to save for tomorrow”.
- Up to eight simultaneous thoughts. Limit new entries to 48 characters, trim whitespace, handle Return, avoid duplicate submission and respect keyboard composition. Show a short inline hint when empty or full.
- Tap a thought to send its star across the sky with a soft falling trail over about 2.5 seconds. Forget its text. Hold for 0.68 seconds to save it locally exactly once. Cancel for a drag or interrupted gesture. Preserve the quiet gold ascent and “It can wait until tomorrow.” Saved lights linger during the descent and dissolve during breathing.
- Show Morning view from the thoughts screen, and Morning on the home screen when saved items exist. Allow immediate review and clearing, plus Return to night. No scheduled reminder or automatic expiry. No saving typed drafts or released thoughts. Store only saved entries as a small protected local file, exclude from backup for device-only behavior, avoid logging text, and use UserDefaults only for non-sensitive preferences. Clearing the last item removes the saved file. Local items can disappear on uninstall.
- When the final active thought leaves, hide the keyboard and all controls, prevent duplicate triggers and allow the final trail 2.7 seconds. Then set journey time t to zero.

## Journey timing in seconds

| t | Visible behavior |
|---|---|
| 0 to 30 | 10 through 1, three seconds each. Centered, straight travel from far away through the camera, no curve or bounce. |
| 30 to 32 | Tiny zero recedes. Soft distant amber afterglow follows. No explosion debris or black disk. |
| 34 to 42 | Gentle acceleration through space. |
| 39 to 48 | One stardust bed forms gradually from the surrounding silver field. |
| 48 to 52, 52 to 58 | INHALE then EXHALE, each coming forward smoothly. |
| 58 to 62, 62 to 68 | Repeat the same two cues once. |
| 68 to 148 | Continue breathing without any words. No affirmations or captions. |
| 148 to 163 | Final fade to true black. Stop drawing when fully black. |
| Tap black | A soft blur clears over about 5.2 seconds back to SLEEP. Stop prior audio with a fade. Reset session state, retain saved stars. |

The breathing loop starts at t = 48 and repeats every 10 seconds. For p = elapsed modulo 10, use smoothstep(p/4) before 4 and 1 − smoothstep((p−4)/6) thereafter. Clamp smoothstep inputs to [0,1]. The blanket rises from a fixed lower edge. Sync the lamp, stars and audio to the same phase. Gentle motion is more important than dramatic depth.

## Bed art direction

A small warm lamp sits on the left, then a gold frame, ivory pillow, a dark hint of a head with one delicate closed eyelid, and a soft body-shaped quilt made of lavender stardust. No skin rendering, hairstyle, gender markers or detailed face. A trail of three particle-drawn golden Z shapes rises and fades above the pillow. Keep the outer star clouds airy with dark space for the breathing prompts. Preserve the silhouette across screen sizes. Do not replace it with a stock image or emoji. No ocean, alternate worlds, brain or orbital lines.

## 3 AM Rescue

Hold SLEEP for at least 0.65 seconds and release. The stars slow during the hold. Over 0–10 seconds the title dissolves, 10–30 seconds reveal sparse fairy lights, 30–60 seconds pulse gently with breathing, 60–90 seconds fade to black. Skip input, counting, bed and instructions. If enabled, quiet music fades in over 10 seconds and out from 90 to 180 seconds. Tapping black returns home. Reduce Motion should suppress rapid camera travel and large scaling.

## Audio map

- Audio/Veil-of-Night.wav is the 36-second stereo entrance track.
- Audio/low-tide-satellites-clean.mp3 is the five-minute stereo journey and rescue track. It replaces Golden Drift everywhere. Both sources are 48 kHz. Prefer these originals over the compressed mono HTML embeds.
- Normal sound choices are off, 10, 30 or 60 minutes. Fade the opening down over about 2.5 seconds as the journey track fades up over 2.6 seconds. Use an independent audio deadline so music can continue after visual black. Fade out over the final 10 seconds. Do not restart the music at zero or when the bed appears.
- Use AVAudioEngine with player nodes and smooth gain and low-pass changes. For full breath intensity b, the reference gain multiplier is 0.50 + 0.50b and cutoff is 390 + 1460b² Hz. Ease the effect in and out. See automate() for interpolation. Treat the Web Audio values as starting points and check on iPhone speakers and headphones.
- Test the actual loop seams. The web version overlaps 6 seconds on the entrance and 2 seconds on the journey. The long track has a quiet tail, so check for long silent gaps and adjust the playback overlap if needed. Keep the source files intact. Avoid loading the entire five-minute PCM track into memory. Use playback-only audio with background audio capability for intentional listening. Pause on headphone disconnect. Never use silent playback to keep the process alive.

## Source map

Search Reference/journey-readable.txt for renderGodRays, render, passage, addStar, keep, morning, fall, numeral, finale, makeNight, haven, cue, wake, night, automate and playMusic. The active code and this brief supersede unused CSS and legacy variables. Frame filenames beginning with t are seconds from countdown start. The canvas frames omit DOM overlays, WebGL and audio. Use the live HTML for those details.
