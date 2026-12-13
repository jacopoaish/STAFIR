# Stafir — Pics Revolution

**An AI-powered photo and video manager that finds any picture in a library of hundreds of thousands of files, just by describing it.**

Android · macOS (Apple Silicon) · on-device AI · Italian and English

🇮🇹 [Versione italiana](README.it.md)

---

## Why Stafir exists

Once a photo library grows past a few thousand files, it stops being useful. Scrolling through 100,000 pictures to find one moment doesn't work, folders are never up to date, and most gallery apps either search poorly or upload your photos to the cloud to understand them.

Stafir was built to solve that problem: it analyses the whole library **on the device**, and lets you find things the way you would ask a person:

> *"Marco at the beach in 2023"* · *"snowy mountains"* · *"WhatsApp screenshots from 2024"* · *"receipts"* · *"videos of Anna"*

Under the search bar, Stafir shows what it understood, so you always know why you got those results.

## What it does

**Find**
- Natural-language search, typed or dictated, plus tap-to-filter chips
- Recognition of scenes and objects (400+ categories) in photos and in key frames of videos
- Faces and people: faces are grouped automatically; name a person once and the name applies to every photo and video. Manual corrections ("not him", "another person", merge, hide) are never overwritten by later analysis
- Text in images (OCR), with receipts recognised from words and prices
- Places from GPS **without internet** (city, region, country)
- Where a file came from: camera, WhatsApp, Telegram, screenshots, downloads

**Organise**
- Commands in plain language, always executed after confirmation: create an album, move to a folder, add to favourites, delete, share
- Albums that don't duplicate files
- A grid built for huge libraries: month headers, fast scroll by date, select all, select a whole month

**Edit**
- Photo editor: subject detection (blurred, white or transparent background, colour on the subject), blur and motion-blur correction
- Video editor: trim without re-encoding, cut out segments, change speed, rotate, merge several videos

## Privacy by design

- All analysis runs on the device. The core app needs no internet access.
- Files are never copied: Stafir reads the same library as the system gallery and stores only metadata and labels.
- Nothing is deleted without the system's own confirmation.
- Google Lens is available as an optional button, and a photo is sent only when you tap it.

## Under the hood

| Area | Technology |
|---|---|
| Android app | Kotlin, Jetpack Compose (Material 3), WorkManager |
| Mac app | Swift (Swift Package), SQLite |
| Database and search | Room + full-text search, SQL query builder |
| Recognition | Google ML Kit (image labeling, face detection, text recognition, subject segmentation) |
| Face matching | FaceNet 128-d embeddings (TensorFlow Lite) with automatic clustering |
| Places | Offline geocoder built from GeoNames (CC BY 4.0) |
| Video | Media3 Transformer |
| Language | Rule-based Italian query and command parser, under 1 ms per query |

The Android code is split into independent modules: `domain` (pure Kotlin, testable without a phone), `core` (database, sync, search), `ai` (recognisers) and `app` (interface and background work).

Analysis runs in the background **only while charging**, with heat protection and automatic resume. A built-in **quality bench** lets you label your own photos and measure precision, recall and speed on real data.

## Quality and testing

Every push goes through GitHub Actions:

1. unit tests (query parser, vocabulary, quality metrics, a real database via Robolectric);
2. signed builds;
3. an **end-to-end test on an Android emulator**: it loads sample photos and videos with dates and GPS, walks through onboarding, runs searches, opens the viewer and the video player, saves screenshots and checks that the app never crashes;
4. a Release is published **only if every step passes**.

## Status

| Phase | Content | Status |
|---|---|---|
| 1 | Gallery, recognition, natural-language search, places, sources | ✅ |
| 2 | Faces and people, albums, commands, OCR, photo and video editor | ✅ |
| Next | Search by visual similarity (multilingual CLIP), a small on-device language model for complex requests, carousels and reels | 🔜 |

Builds are available in [Releases](../../releases): APK for Android, ZIP for Mac (Apple Silicon).

## How it is built

Stafir is developed by directing AI coding agents (Claude Code and OpenAI Codex). I define the product and every requirement, review each change against the previous version, and test every build on real devices and through the automated pipeline above.

Working this way taught me that AI-written software has to be checked all the time: models add rules nobody asked for, change things that already worked and drift away from the original design. The quality bench and the emulator tests exist for exactly that reason.

---

*Author: Jacopo Abuaisheh*
