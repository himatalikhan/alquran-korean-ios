# Al-Quran Korean — iOS (SwiftUI) Port

Native iOS port of the Android Quran recitation app
(`com.zubairahmed.quranrecitation.korea`, Android v8.0, Kotlin / Jetpack Compose),
built in SwiftUI for iOS 17+, Swift 5.9, with **no third-party dependencies**
(URLSession + AVFoundation + UserDefaults only).

## What is in this folder

```
AlQuranKorean-iOS/
├── AlQuranKorean.xcodeproj/project.pbxproj   # hand-written, opens in Xcode
├── AlQuranKorean/
│   ├── AlQuranKoreanApp.swift   # @main App struct, TabView (Surahs / Bookmarks / Prayer / Settings)
│   ├── Models.swift             # SurahInfo, AyahItem, AppLanguage, RecitationMode,
│   │                            #   KoreanEdition, PrayerCityPreset (lat/lon from Android)
│   ├── SurahCatalog.swift       # ALL 114 surahs — generated programmatically from
│   │                            #   Android SurahCatalog.kt (verified: 114 entries, 6,236 ayahs)
│   ├── AppSettings.swift        # UserDefaults store, Android PreferencesRepository defaults
│   ├── QuranApiService.swift    # URLSession; same endpoints as Android QuranApiService.kt
│   ├── AudioService.swift       # AVPlayer; EveryAyah Al-Shatri per-ayah + R2 full-surah
│   ├── PrayerService.swift      # Aladhan prayer times + great-circle Qibla bearing
│   ├── ReminderScheduler.swift  # UNUserNotificationCenter daily reminder
│   ├── Tajweed.swift            # SIMPLIFIED tajweed tinting (see below)
│   ├── HomeScreen.swift         # Surah list, search, continue-reading, bookmarks list
│   ├── ReaderScreen.swift       # Reader, font sliders, display modes, playback bar
│   ├── PrayerView.swift         # Prayer times, next-prayer highlight, Qibla dial
│   ├── SettingsScreen.swift     # Language, theme, edition, reminder, credits
│   ├── Info.plist               # Bundle id, version 1.0 (1), background audio + fetch
│   └── Assets.xcassets/         # AppIcon placeholder + AccentColor
└── README-iOS.md                # this file
```

## Build steps (Mac only — no IPA can be built on Linux)

1. **Mac + Xcode:** macOS with Xcode 15 or later (iOS 17 SDK). Open
   `AlQuranKorean.xcodeproj` in Xcode.
2. **Apple Developer Program — $99/year:** enrol at
   <https://developer.apple.com/programs/> with the same Apple ID you will
   sign with. A free Apple ID can run the app on your own iPhone for testing,
   but App Store / TestFlight distribution requires the paid program.
3. **Signing:** in Xcode, select the `AlQuranKorean` target → *Signing &
   Capabilities* → check *Automatically manage signing*, pick your Team.
   Bundle identifier is already set to
   `com.zubairahmed.quranrecitation.korea`.
4. **Run on a device/simulator:** choose an iPhone simulator (iOS 17+) and
   press Run (⌘R). For a real iPhone, connect it, trust the computer, and
   select it as the run destination.
5. **Archive for TestFlight:** Product → Archive → Distribute App →
   *App Store Connect* → upload. Then in App Store Connect, add the build to
   TestFlight and invite testers (internal testers get it immediately;
   external testers need Apple's beta review first).
6. **App Store Connect listing checklist:**
   - App name: **Al-Quran Korean**; subtitle, keywords (Quran, Korean, 성 꾸란, تلاوت).
   - Screenshots: 6.5" and 5.5" iPhone (Home, Reader, Prayer, Settings).
   - Description in Korean + English (+ Urdu), support URL, marketing URL.
   - **Privacy policy URL (required)** — the app makes network requests to
     Quran.com, QuranEnc, AlQuran Cloud, jsDelivr, EveryAyah and Aladhan;
     it collects no personal data itself. Host a short privacy policy page
     and link it in App Store Connect.
   - Age rating questionnaire; category: Reference / Education.
   - Export compliance: no encryption beyond standard HTTPS — answer
     accordingly in App Store Connect.
7. **First-run checks:** open Surah 1 (Al-Fatihah) — Arabic + Korean should
   load; tap play — Al-Shatri audio should start; open Prayer — Seoul times
   should load; check Settings → Credits.

## Endpoints used (same as Android — nothing invented)

| Data | Endpoint |
|---|---|
| Arabic Uthmani | `api.quran.com/api/v4/quran/verses/uthmani?chapter_number=N`, fallback `api.alquran.cloud/v1/surah/N/quran-uthmani` |
| Korean | `quranenc.com/api/v1/translation/sura/<korean_hamid \| korean_rwwad>/N` |
| Urdu (Jalandhry) | `api.alquran.cloud/v1/surah/N/ur.jalandhry` |
| English (Mufti Taqi Usmani) | `cdn.jsdelivr.net/gh/fawazahmed0/quran-api@1/editions/eng-muftitaqiusmani/N.json`, fallback Quran.com translations |
| Per-ayah Arabic audio | `everyayah.com/data/Abu_Bakr_Ash-Shaatree_128kbps/SSAAAYYY.mp3` |
| Full-surah Korean / Shuraim audio | `pub-86d98bfd739d48929f38b0bb1bb687ae.r2.dev/NNN.mp3` (user's own stream, as in Android) |
| Verse timings (full-surah sync) | `api.quran.com/api/v4/chapter_recitations/10/N?segments=true` |
| Prayer times | `api.aladhan.com/v1/timings/DD-MM-YYYY?latitude=..&longitude=..&method=3` |

## What was NOT ported (and why)

- **Android TV second screen** (`QuranTvPresentation` / `TvDisplayManager`):
  not ported. On iOS, use AirPlay / external-display mirroring — AVPlayer
  audio and the reader view mirror to a TV over AirPlay automatically.
  A dedicated tvOS target is a separate project.
- **Android Room database → UserDefaults JSON** for bookmarks and settings.
  The data set is tiny (bookmarks + preferences); SwiftData was not needed.
- **ExoPlayer / MediaSession → AVPlayer + MPNowPlayingInfoCenter.**
- **batoulapps Adhan library (offline prayer calculation) → Aladhan API.**
  Prayer times therefore need internet; Qibla bearing is computed offline
  with the same great-circle formula as Android.
- **Tajweed:** the Android `TajweedAnnotator` rule set was NOT ported.
  `Tajweed.swift` only tints shaddah/maddah marks gold and sukun emerald
  as a visual aid. Do **not** present it as full tajweed rules.
- **Arabic font:** Android bundles Amiri.ttf / Lateef / Noto Nastaliq.
  This build uses the iOS system font for Arabic. For a closer match, add
  `Amiri.ttf` from the Android `res/font` folder to the Xcode target and
  set the Arabic font name in `AyahCard` / `TajweedText`.
- **App icon:** `AppIcon.appiconset` contains the Android launcher icon as a
  **placeholder**. Replace it with a proper 1024×1024 PNG before submitting
  to the App Store.

## Verification done on Linux (this machine)

- `SurahCatalog.swift` generated by a Python script parsing
  `SurahCatalog.kt` — **114 `SurahInfo` entries, numbers 1–114, 6,236 ayahs
  total** (matches the Quran).
- `swift` / Xcode are **not available on this Linux machine**, so the project
  could **not** be compiled here. The `.pbxproj` was hand-written and checked
  structurally (balanced braces, every referenced file exists, separate
  project/target build configurations); it must be opened in Xcode on a Mac
  to confirm it builds. Expect at most minor fixes on first Xcode open
  (e.g. asset warnings).
- No new audio URLs or translations were invented; every URL above is copied
  from the Android source.
