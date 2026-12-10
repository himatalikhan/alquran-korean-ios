# Build 8 — progress snapshot (saved 2026-12-08, 07:41 CST)

Quota was about 90% used when this was written; weekly reset is
Thursday 2026-12-10, 3:18 PM CST. If work stops at the quota limit,
everything below is on disk and safe — resume after the reset.

## Where the work lives
- `files/ios-app/build8/` — the build-8 working set (15 Swift files,
  fetched from GitHub main 2026-12-08; the local project copy at
  `AlQuranKorean-iOS/` is STALE, never use it).
- `files/ios-app/shatri-korean-paired/` — the paired-mode package
  (6 files + README), already zipped and delivered. This is the base
  the build-8 set was built from; the build8/ copies are now ahead of
  it (workers are editing them), so do NOT copy the paired package
  over build8/ again.
- Scope authority: `~/workspace/goals/quran-recitation-app-in-korean-and-arabic/GOAL.md`
  ("Build 8" sections + the STARTED note at the end).

## Done
- Paired mode (Arabic + Korean) merged into build8/ and changed to
  ANY reciter at his request (Settings reciter, default Shatri):
  Shatri/Basit via per-ayah files; Afasy/Saud via the chapter-audio
  path with a separate Korean player (`playKoreanAyahAudioSeparate`).
  Worker URL for Korean audio:
  `https://korean-ayahs.himatali.workers.dev/` (verified live, all
  6,236 clips). Now Playing names the Settings reciter + " + Korean".
- Build-8 edits already present (checked 07:41): markers for
  isti'adha / Shamshad default / Emerald Black / test notification
  in AppSettings, AudioService, Models, ReminderScheduler,
  SettingsScreen; ReaderScreen and MushafView actively being edited.

## DONE — packaged 2026-12-08 08:07 CST
- Full build 8 complete (coordinator + 7 workers). Package:
  `files/ios-app/AlQuranKorean-Build8.zip` (112,929 bytes, 18 files,
  repo layout like build 7). Version 1.0 (8) — verified: CFBundleVersion
  8, CURRENT_PROJECT_VERSION 8 in all 4 configs, SettingsScreen
  "1.0 (8)", no "1.0 (7)" left, TransliterationGenerator in pbxproj.
- NOT compiled — no Swift compiler on the VM. Do NOT claim the build
  passes until Codemagic goes green after his GitHub upload.
- Next: he uploads the zip to GitHub via web, runs Codemagic, then a
  real-iPhone tester checks Arabic then Korean per ayah.

## In progress (coordinator subagent, started 07:31 CST)
Areas A–F from the coordinator brief: A audio/recitation, B reading
UI, C themes/home/settings, D translations/text, E Siri, F reminders.
CarPlay is EXCLUDED (no Apple approval yet).

## Not yet done
- Version bump to 1.0 (8) — happens ONCE at packaging (Info.plist,
  .xcodeproj, SettingsScreen "1.0 (8)"); those files are NOT in
  build8/, fetch them from GitHub main at packaging time.
  CORRECTION 2026-12-10 (cold-audit fix m-T5): this is now false for
  Info.plist — it IS in build8/ and already at CFBundleVersion 11 /
  1.0 (build 11, see the section at the end of this file). Only the
  .xcodeproj still lives outside build8/ (Info.plist and
  SettingsScreen.swift are both in build8/).
- Final verification per file (diff review in full, braces, exhaustive
  switches), final zip + README, GitHub upload by him, Codemagic run.
  Do NOT claim the build passes until Codemagic goes green.

## How to resume after a pause/restart
1. Read GOAL.md build-8 sections and this file.
2. Check build8/ file mtimes and grep the markers above to see what
   is done.
3. Re-verify each edited file by diff (read hunks in full, never grep
   alone — a past script bug duplicated `case .english:` lines
   invisibly to grep), braces balanced, switches exhaustive.
4. Finish the remaining areas, do the version-8 packaging step, zip
   and deliver. Upload nothing to GitHub on his behalf.

## Build 10 — Android-adopted "easy" features (added 2026-12-09, NOT packaged, NOT compiled)
Agreed with him on the 2026-12-09 voice call: the easy Android items go into build 10, the bigger ones (word highlighting, Hifz loop, car mode, simple mode, bookmark notes, live Qibla compass) go to build 11. Worked only in build8/; AppSettings.swift and AlQuranKoreanApp.swift NOT touched (another agent is editing those for the language prompt in the same turn). No zip built, no build attempted — no Swift compiler on the VM. Do NOT claim the build passes until Codemagic goes green.

1. Seven new reciters (Models.swift QuranReciter + AudioService istiaadhaURL): Abdul Basit Mujawwad, Husary, Sudais, Muaiqly, Ghamdi, Rifai, Dosari — same pattern as Noreen (per-ayah EveryAyah folders, appear automatically in reciter pickers via allCases). Every folder verified live 2026-12-09 (001001.mp3 HTTP 200 for all seven; folder names are the Android app's, including "Ghamadi" and "Ad-Dussary"). Quran.com ids from the Android app (Mujawwad 1, Husary 6, Sudais 3, Muaiqly 9, Ghamdi 5, Rifai 12, Dosari 97). Isti'adha in own voice where it exists: Husary and Ghamdi host audhubillah.mp3 (verified 200); the other five fall back to Shatri's (verified 404). New QuranReciter.downloadEveryAyahFolder (64kbps where it exists — Husary/Sudais/Rifai verified 200; otherwise the streaming folder) replaces the old derived downloadFolder, which broke for Muaiqly ("MaherAlMuaiqly128kbps" derived "_64kbps") and 404'd for Mujawwad/Ghamdi/Dosari. NO EveryAyah folder failed the live check — all seven added.
2. Sepia Sandstone theme (Models.swift): new AppThemeMode.sepiaSandstone + palette (background #F3E9D2, surface #E8DBC0, bronze accent #9A6B26, espresso text #2B2118) + themeSepiaLabel in all six languages.
3. Theme swatch picker (SettingsScreen.swift ThemeSwatchPicker): replaces the plain text theme Picker — each theme is a row in its own colours (background, surface strip, accent dot) with a checkmark on the selected one (Android ThemeSwatchSelector parity).
4. Player-bar seek slider + ±10 s skip (AudioService currentPosition/currentDuration via the periodic time observer; ReaderScreen seek row with gobackward.10/goforward.10 + m:ss labels; past the end moves on like Next). Hidden while TTS speaks (duration 0).
5. Auto-cache/precache (DownloadStore.precacheUpcomingAyahs, lookahead 5, hooked in playAyah): writes into the same per-ayah layout playback reads, NOT recorded as downloaded; atomic writes; best-effort. Arabic ayah audio only — Korean clips are not precached (no local cache exists for them).
6. Auto-reconnect with backoff (AudioService: handlePlaybackFailure/retryCurrentAyah/cancelReconnect + NWPathMonitor; ReaderScreen shows the reconnecting label): up to 10 attempts, delays 1.5 s → 30 s (Android parity); retries the current ayah in whatever mode was playing; a loaded item (.readyToPlay) ends the chain; stop/next/previous cancel it; the monitor retries at once when the network returns. TTS, intro clips and Korean/translation clips keep their old behaviour (skip/advance, no reconnect).

REQUIRED FOLLOW-UP — Sepia theme breaks compilation until one line lands in AlQuranKoreanApp.swift (edited by the other agent in this same turn, do NOT edit it from here): its exhaustive colorScheme switch needs `case .sepiaSandstone: return .light`. Without that line Codemagic will fail. Also NOT done: Siri name resolution for the seven new reciters (resolveReciter in AlQuranKoreanApp.swift has no branches for them — they cannot be picked by voice yet, only in Settings/reader pickers); Korean-clip precache (see 5); a stall timeout for a retry whose item never loads nor fails (relies on AVPlayer's own load timeout).

## Build 10 — follow-up fixes (main agent, 2026-12-09, after the easy-features subagent finished)
- Added the missing `case .sepiaSandstone: return .light` to the exhaustive `colorScheme` switch in AlQuranKoreanApp.swift — without it Codemagic would fail. Read back in full; switch is now exhaustive (system, light, dark, emeraldBlack, sepiaSandstone).
- Siri name resolution for the seven new reciters (resolveReciter in AlQuranKoreanApp.swift): Mujawwad, Husary, Sudais, Muaiqly, Ghamdi (also "ghamadi"), Rifai, Dosari (also "dussary"/"dossary"). Mujawwad is checked BEFORE "basit" — "Abdul Basit Mujawwad" contains "basit" and would otherwise resolve to plain Abdul Basit. Also updated the Siri reciter parameter description and the unknown-reciter dialog to list all twelve reciters.
- No duplicated case labels in the subagent's four edited files (checked line by line, 2026-12-09).

## DONE — packaged build 10, 2026-12-09 16:48 CST
- Package: `files/ios-app/AlQuranKorean-Build10.zip` (147,084 bytes, 23 entries, repo layout like build 9 but with ALL 16 Swift files — build 9's zip had only 11; the other 5 were already on GitHub main).
- Version 1.0 (10) verified from the extracted zip: CFBundleVersion 10, CURRENT_PROJECT_VERSION 10 in all 4 configs, MARKETING_VERSION 1.0, SettingsScreen "1.0 (10)", no "1.0 (9)" and no v9 anywhere. Braces/parens balanced in AlQuranKoreanApp, SettingsScreen, Models, AudioService, ReaderScreen.
- Before packaging, build8/ was diffed file-by-file against GitHub main (2026-12-09): exactly 10 files differ, all explained by build-10 work (rename, language prompt, Urdu migration, overlap wait, translation advance, Korean-only, Noreen + 7 reciters, Sepia, menu panel, medallion, seek, precache, reconnect, new Siri intents). The other 7 files are byte-identical to main — nothing stale was packed.
- pbxproj taken from GitHub main (it already references all 16 Swift files); only the 4 version numbers changed.
- NOT compiled — no Swift compiler on the VM. Do NOT claim the build passes until Codemagic goes green after his GitHub upload.
- Next: he uploads the zip to GitHub via web, runs Codemagic ios-testflight, then a real-iPhone tester checks it. Per his 2026-12-09 decision: build 10 → TestFlight tester → App Store launch (the 2026-12-04 launch hold is lifted). Store listing still needs screenshots, privacy-policy URL, support URL, description, App Privacy, age rating.

## Build 11 — current Info.plist state (recorded 2026-12-10, cold-audit fix m-T5)
- The "DONE — packaged build 10" section above (version 1.0 (10)) is now
  superseded for the Info.plist state: the Info.plist in build8/ is
  version 1.0 (11) — CFBundleShortVersionString 1.0, CFBundleVersion 11
  (verified from the file itself). Build 11, not build 10, is the
  current version in build8/. The build-10 claims in that section
  (reciters, Sepia, seek, precache, reconnect) are NOT re-verified
  here — they are not checkable from Info.plist.
