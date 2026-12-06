# CARRIER STRIKE — v1.1 Offline Assets (branch: v1.1-offline-assets)
Prepared by Muse, 2026-11-30. Base: v1.1-preparation @ 0fc0be0 (GPT).
Rule honoured: NO existing game file was edited on this branch — everything here is additive. GPT's staged realistic.html and the bundled index.html are untouched.

## 1) Three.js — VENDORED (complete)
GPT's staged realistic.html already points its importmap at local paths:
  "three" -> ./vendor/three/build/three.module.js
  "three/addons/" -> ./vendor/three/examples/jsm/
Those paths are now filled with the exact three@0.160.1 files (jsdelivr npm package):
  vendor/three/build/three.module.js (REVISION '160')
  vendor/three/examples/jsm/objects/Sky.js, Water.js
  vendor/three/examples/jsm/postprocessing/EffectComposer.js, RenderPass.js, ShaderPass.js, MaskPass.js, Pass.js, UnrealBloomPass.js, OutputPass.js
  vendor/three/examples/jsm/shaders/CopyShader.js, LuminosityHighPassShader.js, OutputShader.js
  vendor/three/LICENSE (MIT)
Import closure VERIFIED: every relative import inside the addons resolves to a file above; the only bare specifier is 'three' (importmap). Total 1.3 MB. No further wiring needed — the game runs fully offline as staged.

## 2) Audio — license-clean set BUNDLED
audio/        79 produced voice clips (NovaForce Games TTS production: tower/pilot + v1.26 emotional set; v1.23 radio texture). Ours — store-safe.
audio/real/   5 DVIDS recordings (engine, afterburner, takeoff, landing, deck-ambience), all PUBLIC DOMAIN with named producers; full record in audio/real/LICENSES.md. Conditions: credit requested (see CREDITS.md), no implied DoW endorsement.
Synthesized sounds/music layers in code: ours.

## 3) Historical CC0 replacement record (2026-11-30; two beds subsequently removed)
**Current owner decision, 2026-11-30:** Remove `audio/battle-amb.mp3` and `audio/radio-net.mp3` from playback and the iOS bundle. Only the original NovaForce Games tower/pilot clips and existing game combat effects are used for these layers. Do not restore the previous YouTube-derived beds. `audio/music-action.mp3` remains unchanged. The following records describe the earlier staging and approval, not the current active asset set.
The current web files audio/battle-amb.mp3 (game-derived audio), audio/radio-net.mp3 (real-world radio recording) and audio/music-action.mp3 (undocumented compilation) were intentionally NOT copied — they cannot ship in a store build.
Processed CC0 replacements were staged in audio-candidates/, the owner listened (cc0-preview.mp3) and approved them 2026-11-30 09:18 EST, and on the owner's instruction (09:19 EST) Muse wired them into audio/ under the original filenames the same day. The audio-candidates/ folder was then removed from the bundle (provenance copies stay in the workspace archive). Wired files (sha256, first 16): battle-amb.mp3 946b89c5aedd97c6 / radio-net.mp3 6c30b06c46dce5f6 / music-action.mp3 d83020a1039f3279. Candidate specs as produced:
  battle-amb.cc0.mp3    71.5 s mono 96k  <- qubodup "War Ambience Loop", Freesound #239139, CC0 (source: US Army live-fire video, public domain). Loop tiled x3, loudnorm -16.
  radio-net.cc0.mp3     71.5 s mono 64k  <- qubodup "Battle Ship Carrier Bridge Operations Ambience", Freesound #162255, CC0 (source: US government carrier video, public domain). Densest 0-71.5 s window, bandpass 420-2600 Hz (same texture as current file), loudnorm -19.
  music-action.cc0.mp3  123.4 s stereo 128k <- Juhani Junkala "Epic Boss Battle [Seamlessly Looping]", OpenGameArt, CC0. Full authored loop, loudnorm -14.
  cc0-preview.mp3       39 s listening preview (12 s battle + 12 s radio + 15 s music) for the owner's approval.
Licenses RE-VERIFIED on the source pages at download time, 2026-11-30 ("Creative Commons 0" on both Freesound pages; CC0 badge on the OpenGameArt page).
Provenance note: the two Freesound files were fetched as the site's official HQ preview MP3s (full-length; the originals are FLAC/OGG behind a login). Preview bitrate meets/exceeds the current in-game bed bitrates; if the owner wants the lossless originals, a Freesound account download is the only remaining step.
LEVEL CHECK (2026-11-30, mean volume, ffmpeg volumedetect): battle-amb old -18.3 dB -> new -20.8 dB (bed slightly lower, safer); radio-net old -19.9 -> new -20.3 (equal); music-action old -16.8 -> new -16.1 (equal, cleaner peaks). References: tower clip -17.6, pilot clip -20.7, engine loop -25.3. Gain staging in code is UNCHANGED (ambGain/netGain/musicGain + radio ducking verified read-only), so voice and engine are not masked — beds sit at or below the levels of the approved mix they replace.

## 4) Offline completeness checklist (v1.1 bundle)
[x] carrier-strike/realistic.html (GPT staged, local importmap)
[x] vendor/three/** (this branch)
[x] audio/** voice clips + audio/real/** DVIDS (this branch)
[x] audio/music-action.mp3 — retained CC0 music; battle-amb.mp3 and radio-net.mp3 removed by subsequent owner decision (see §3)
[x] index.html gate -> ./carrier-strike/realistic.html (GPT, 0fc0be0)
[x] No webfonts, no external images (scene fully procedural), no other http references in realistic.html (verified: 0 CDN refs)
[x] CREDITS.md surfaced in-game; updated to reflect the retained CC0 music

## 5) Store blockers outside this branch
- GPT v1.42 bug fixes (portrait radar/MISSILE overlap, career start-screen display + persistence check, SPECIAL debrief denominator -> 9 objectives + 1 safe landing = 10 per owner decision 2026-11-30, ASSIST terrain clearance, arcade PAUSE overlap).
- (closed) Owner listening approval for the CC0 trio — granted and wired 2026-11-30.
