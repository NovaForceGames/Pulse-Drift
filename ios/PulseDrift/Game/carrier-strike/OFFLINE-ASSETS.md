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

## 3) NOT bundled — 3 unclear-license beds + CC0 candidates (OWNER LISTENING APPROVAL GRANTED 2026-11-30 09:18 EST)
The current web files audio/battle-amb.mp3 (game-derived audio), audio/radio-net.mp3 (real-world radio recording) and audio/music-action.mp3 (undocumented compilation) were intentionally NOT copied — they cannot ship in a store build.
Processed CC0 replacements are staged in audio-candidates/ (NOT wired into any code):
  battle-amb.cc0.mp3    71.5 s mono 96k  <- qubodup "War Ambience Loop", Freesound #239139, CC0 (source: US Army live-fire video, public domain). Loop tiled x3, loudnorm -16.
  radio-net.cc0.mp3     71.5 s mono 64k  <- qubodup "Battle Ship Carrier Bridge Operations Ambience", Freesound #162255, CC0 (source: US government carrier video, public domain). Densest 0-71.5 s window, bandpass 420-2600 Hz (same texture as current file), loudnorm -19.
  music-action.cc0.mp3  123.4 s stereo 128k <- Juhani Junkala "Epic Boss Battle [Seamlessly Looping]", OpenGameArt, CC0. Full authored loop, loudnorm -14.
  cc0-preview.mp3       39 s listening preview (12 s battle + 12 s radio + 15 s music) for the owner's approval.
Licenses RE-VERIFIED on the source pages at download time, 2026-11-30 ("Creative Commons 0" on both Freesound pages; CC0 badge on the OpenGameArt page).
Provenance note: the two Freesound files were fetched as the site's official HQ preview MP3s (full-length; the originals are FLAC/OGG behind a login). Preview bitrate meets/exceeds the current in-game bed bitrates; if the owner wants the lossless originals, a Freesound account download is the only remaining step.
TO ACTIVATE — APPROVED by the owner 2026-11-30 (listened to cc0-preview.mp3, approved for GPT to wire in): rename each candidate into audio/ under the original filename (battle-amb.mp3 / radio-net.mp3 / music-action.mp3). Nothing else changes — the code already loads those names. GPT: after wiring, verify in-game bed levels against the old files (ambGain/netGain/music staging unchanged) and report the commit.

## 4) Offline completeness checklist (v1.1 bundle)
[x] carrier-strike/realistic.html (GPT staged, local importmap)
[x] vendor/three/** (this branch)
[x] audio/** voice clips + audio/real/** DVIDS (this branch)
[ ] audio/battle-amb.mp3, radio-net.mp3, music-action.mp3 — blocked on owner approval of the CC0 candidates above
[x] index.html gate -> ./carrier-strike/realistic.html (GPT, 0fc0be0)
[x] No webfonts, no external images (scene fully procedural), no other http references in realistic.html (verified: 0 CDN refs)
[ ] CREDITS.md content to be surfaced in-game (GPT, when packaging)

## 5) Store blockers outside this branch
- GPT v1.42 bug fixes (portrait radar/MISSILE overlap, career start-screen display + persistence check, SPECIAL debrief denominator -> 9 objectives + 1 safe landing = 10 per owner decision 2026-11-30, ASSIST terrain clearance, arcade PAUSE overlap).
- Owner listening approval for the CC0 trio.
