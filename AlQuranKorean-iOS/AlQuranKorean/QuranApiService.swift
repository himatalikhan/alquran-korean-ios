// QuranApiService.swift
// Port of Android QuranApiService.kt — same endpoints, URLSession instead of OkHttp.
// Arabic Uthmani: Quran.com v4, fallback AlQuran Cloud. Korean: QuranEnc.
// Urdu: AlQuran Cloud ur.jalandhry. English (Mufti Taqi Usmani): fawazahmed0 quran-api
// on jsDelivr, fallback Quran.com translations. HTML/footnotes are stripped.
// Build 5: Hindi (hi.hindi), Spanish (es.cortes), Bengali (bn.bengali) and
// transliteration (en.transliteration) from AlQuran Cloud; tafsir from
// Quran.com (160 Urdu, 169 English, 381 Bengali) and spa5k tafsir_api
// (hindi/spanish-mokhtasar via jsDelivr, bengali-mokhtasar via
// raw.githubusercontent.com); word-by-word from Quran.com v4. Only the
// selected language's translation is fetched per surah.

import Foundation

enum QuranApiError: Error, LocalizedError {
    case invalidURL(String)
    case httpStatus(Int, String)
    case emptyBody(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let u): return "Invalid URL: \(u)"
        case .httpStatus(let code, let u): return "HTTP \(code) for \(u)"
        case .emptyBody(let u): return "Empty response body for \(u)"
        case .decoding(let d): return "Decoding failed: \(d)"
        }
    }
}

final class QuranApiService {
    static let shared = QuranApiService()
    private let session: URLSession

    // Same constants as Android QuranApiService.Companion
    static let saudAlShuraimReciterId = 10
    static let r2BaseAudioURL = "https://pub-86d98bfd739d48929f38b0bb1bb687ae.r2.dev"
    /// Waheed + Korean files on the user's own Cloudflare Worker (https).
    /// Same Aswat Al-Islam originals (Waheed Zafar Qasmi's Arabic + Zubair's
    /// own Korean translation recording, 2000), re-hosted at
    /// quran-korean-waheed.himatali.workers.dev — no ATS exception needed.
    static let waheedBaseURL = "https://quran-korean-waheed.himatali.workers.dev"
    /// Surahs split into parts on the Worker (121 files total).
    static let waheedSplitSurahs: [Int: Int] = [2: 4, 3: 2, 4: 2, 6: 2, 7: 2]

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        session = URLSession(configuration: config)
    }

    // MARK: - Low level

    private func getString(_ urlString: String) async throws -> String {
        guard let url = URL(string: urlString) else { throw QuranApiError.invalidURL(urlString) }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw QuranApiError.decoding(urlString) }
        guard (200..<300).contains(http.statusCode) else { throw QuranApiError.httpStatus(http.statusCode, urlString) }
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
            throw QuranApiError.emptyBody(urlString)
        }
        return text
    }

    private func getJSON(_ urlString: String) async throws -> [String: Any] {
        let text = try await getString(urlString)
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw QuranApiError.decoding(urlString)
        }
        return obj
    }

    // MARK: - HTML cleaning (mirrors Android cleanHtmlText)

    static func cleanHtmlText(_ raw: String) -> String {
        var text = raw
        // Remove <sup> footnotes entirely, like Android's supFootnoteRegex.
        text = text.replacingOccurrences(of: "<sup[^>]*>.*?</sup>", with: "", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
        // Collapse whitespace.
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isValidEnglishTranslation(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let latin = trimmed.unicodeScalars.filter { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }.count
        return latin > 0
    }

    // MARK: - Arabic (Uthmani)

    /// Quran.com v4 Uthmani verses, with AlQuran Cloud fallback — as in Android fetchUthmaniArabic.
    func fetchUthmaniArabic(surahNumber: Int) async throws -> [Int: String] {
        let surah = min(max(surahNumber, 1), 114)
        do {
            let url = "https://api.quran.com/api/v4/quran/verses/uthmani?chapter_number=\(surah)"
            let json = try await getJSON(url)
            if let verses = json["verses"] as? [[String: Any]] {
                var out: [Int: String] = [:]
                for v in verses {
                    if let key = v["verse_key"] as? String,
                       let ayah = Int(key.split(separator: ":").last ?? ""),
                       let text = v["text_uthmani"] as? String {
                        out[ayah] = Self.cleanHtmlText(text)
                    }
                }
                if !out.isEmpty { return out }
            }
            throw QuranApiError.decoding(url)
        } catch {
            // Fallback: AlQuran Cloud quran-uthmani edition.
            let url = "https://api.alquran.cloud/v1/surah/\(surah)/quran-uthmani"
            let json = try await getJSON(url)
            guard let data = json["data"] as? [String: Any],
                  let ayahs = data["ayahs"] as? [[String: Any]] else {
                throw QuranApiError.decoding(url)
            }
            var out: [Int: String] = [:]
            for a in ayahs {
                if let n = a["numberInSurah"] as? Int, let text = a["text"] as? String {
                    out[n] = Self.cleanHtmlText(text)
                }
            }
            return out
        }
    }

    // MARK: - Korean (QuranEnc, with fallbacks)

    /// Korean text for a surah, guaranteed to be the selected language.
    /// QuranEnc's Rowwad text is EMPTY for surahs 14-35 (verified live
    /// 2026-12-03: every "translation" is ""), which left those surahs
    /// with no Korean text — so the English secondary line was all the
    /// user saw, i.e. English "instead of" Korean. An empty or partial
    /// result therefore falls through to the next source instead of
    /// being returned: the other QuranEnc edition, then AlQuran Cloud
    /// ko.korean (same Hamid Choi text, verified live). Only if all
    /// three fail does this throw, so the surah shows a load error
    /// rather than another language's text.
    func fetchKoreanTranslation(surahNumber: Int, edition: KoreanEdition) async throws -> [Int: String] {
        if let map = try? await fetchKoreanQuranEnc(surahNumber: surahNumber, edition: edition) {
            return map
        }
        let other: KoreanEdition = edition == .rowwad ? .hamid : .rowwad
        if let map = try? await fetchKoreanQuranEnc(surahNumber: surahNumber, edition: other) {
            return map
        }
        return try await fetchKoreanAlQuranCloud(surahNumber: surahNumber)
    }

    /// One QuranEnc edition. Throws when the result is empty or
    /// incomplete, so the caller falls through to the next source.
    private func fetchKoreanQuranEnc(surahNumber: Int, edition: KoreanEdition) async throws -> [Int: String] {
        let surah = min(max(surahNumber, 1), 114)
        let url = "https://quranenc.com/api/v1/translation/sura/\(edition.apiKey)/\(surah)"
        let json = try await getJSON(url)
        // QuranEnc returns { "result": [ { "id": "8", "sura": "2", "aya": "1",
        // "translation": "..." }, ... ] }. NOTE: "id" is the GLOBAL verse
        // number across the whole Quran (surah 2 starts at id 8), NOT the
        // ayah number inside the surah — the old code keyed on "id", so
        // ayahs 1-7 got no Korean text at all and the rest showed another
        // ayah's translation, shifted by the surahs before it. The ayah
        // number inside the surah is the "aya" field — use that.
        var out: [Int: String] = [:]
        guard let result = json["result"] as? [[String: Any]], !result.isEmpty else {
            throw QuranApiError.decoding(url)
        }
        for item in result {
            guard let text = item["translation"] as? String else { continue }
            let cleaned = Self.cleanHtmlText(text)
            guard !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            if let aya = item["aya"] as? String, let ayah = Int(aya) {
                out[ayah] = cleaned
            } else if let aya = item["aya"] as? Int {
                out[aya] = cleaned
            } else if let id = item["id"] as? String, let ayah = Int(id) {
                out[ayah] = cleaned
            } else if let id = item["id"] as? Int {
                out[id] = cleaned
            }
        }
        // Incomplete (some ayahs missing or empty) counts as failure:
        // a partial Korean map would show English for the missing ayahs.
        guard out.count == result.count else { throw QuranApiError.decoding(url) }
        return out
    }

    /// Last-resort Korean text: AlQuran Cloud ko.korean edition.
    /// Same shape as the Urdu fetch below.
    private func fetchKoreanAlQuranCloud(surahNumber: Int) async throws -> [Int: String] {
        let surah = min(max(surahNumber, 1), 114)
        let url = "https://api.alquran.cloud/v1/surah/\(surah)/ko.korean"
        let json = try await getJSON(url)
        guard let data = json["data"] as? [String: Any],
              let ayahs = data["ayahs"] as? [[String: Any]] else {
            throw QuranApiError.decoding(url)
        }
        var out: [Int: String] = [:]
        for a in ayahs {
            if let n = a["numberInSurah"] as? Int, let text = a["text"] as? String {
                let cleaned = Self.cleanHtmlText(text)
                if !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    out[n] = cleaned
                }
            }
        }
        guard !out.isEmpty else { throw QuranApiError.decoding(url) }
        return out
    }

    // MARK: - Urdu (Jalandhry)

    func fetchUrduJalandhry(surahNumber: Int) async throws -> [Int: String] {
        let surah = min(max(surahNumber, 1), 114)
        let url = "https://api.alquran.cloud/v1/surah/\(surah)/ur.jalandhry"
        let json = try await getJSON(url)
        guard let data = json["data"] as? [String: Any],
              let ayahs = data["ayahs"] as? [[String: Any]] else {
            throw QuranApiError.decoding(url)
        }
        var out: [Int: String] = [:]
        for a in ayahs {
            if let n = a["numberInSurah"] as? Int, let text = a["text"] as? String {
                out[n] = Self.cleanHtmlText(text)
            }
        }
        return out
    }

    // MARK: - Hindi / Spanish / Bengali (AlQuran Cloud)

    /// One AlQuran Cloud surah edition, same shape as the Urdu fetch.
    private func fetchAlQuranCloudTranslation(surahNumber: Int, edition: String) async throws -> [Int: String] {
        let surah = min(max(surahNumber, 1), 114)
        let url = "https://api.alquran.cloud/v1/surah/\(surah)/\(edition)"
        let json = try await getJSON(url)
        guard let data = json["data"] as? [String: Any],
              let ayahs = data["ayahs"] as? [[String: Any]] else {
            throw QuranApiError.decoding(url)
        }
        var out: [Int: String] = [:]
        for a in ayahs {
            if let n = a["numberInSurah"] as? Int, let text = a["text"] as? String {
                out[n] = Self.cleanHtmlText(text)
            }
        }
        return out
    }

    /// Hindi — Suhel Farooq Khan and Saifur Rahman Nadwi (verified live 2026-12-05).
    func fetchHindiTranslation(surahNumber: Int) async throws -> [Int: String] {
        try await fetchAlQuranCloudTranslation(surahNumber: surahNumber, edition: "hi.hindi")
    }

    /// Spanish — Julio Cortes (verified live 2026-12-05).
    func fetchSpanishTranslation(surahNumber: Int) async throws -> [Int: String] {
        try await fetchAlQuranCloudTranslation(surahNumber: surahNumber, edition: "es.cortes")
    }

    /// Bengali — Muhiuddin Khan (verified live 2026-12-05).
    func fetchBengaliTranslation(surahNumber: Int) async throws -> [Int: String] {
        try await fetchAlQuranCloudTranslation(surahNumber: surahNumber, edition: "bn.bengali")
    }

    // MARK: - Transliteration (one shared Roman line)

    /// AlQuran Cloud en.transliteration — the single Roman line shown under
    /// each ayah when the transliteration toggle is on (off by default).
    func fetchTransliteration(surahNumber: Int) async throws -> [Int: String] {
        try await fetchAlQuranCloudTranslation(surahNumber: surahNumber, edition: "en.transliteration")
    }

    // MARK: - English (Mufti Taqi Usmani)

    func fetchEnglishTaqiUsmani(surahNumber: Int) async throws -> [Int: String] {
        let surah = min(max(surahNumber, 1), 114)
        // Primary: fawazahmed0 quran-api edition eng-muftitaqiusmani (as in Android).
        do {
            let url = "https://cdn.jsdelivr.net/gh/fawazahmed0/quran-api@1/editions/eng-muftitaqiusmani/\(surah).json"
            let json = try await getJSON(url)
            // Shape: { "chapter": N, "verses": [ { "verse": N, "translation": "..." } ] }
            // or { "1": "...", "2": "..." } — handle both.
            var out: [Int: String] = [:]
            if let verses = json["verses"] as? [[String: Any]] {
                for v in verses {
                    if let n = v["verse"] as? Int, let text = v["translation"] as? String {
                        out[n] = Self.cleanHtmlText(text)
                    }
                }
            } else {
                for (key, value) in json {
                    if let n = Int(key), let text = value as? String {
                        out[n] = Self.cleanHtmlText(text)
                    }
                }
            }
            let valid = out.filter { Self.isValidEnglishTranslation($0.value) }
            if !valid.isEmpty { return valid }
            throw QuranApiError.decoding(url)
        } catch {
            // Fallback: Quran.com translations (resolve the Taqi Usmani translation id first).
            let list = try await getJSON("https://api.quran.com/api/v4/resources/translations?language=en")
            var translationId: Int?
            if let translations = list["translations"] as? [[String: Any]] {
                for t in translations {
                    let name = ((t["author_name"] as? String) ?? "") + " " + ((t["name"] as? String) ?? "")
                    if name.localizedCaseInsensitiveContains("Taqi Usmani") || name.localizedCaseInsensitiveContains("Mufti Taqi") {
                        translationId = t["id"] as? Int
                        break
                    }
                }
            }
            guard let tid = translationId else { throw QuranApiError.decoding("quran.com translations list") }
            var out: [Int: String] = [:]
            var page = 1
            while true {
                let url = "https://api.quran.com/api/v4/verses/by_chapter/\(surah)?translations=\(tid)&per_page=300&page=\(page)"
                let json = try await getJSON(url)
                guard let verses = json["verses"] as? [[String: Any]], !verses.isEmpty else { break }
                for v in verses {
                    if let key = v["verse_key"] as? String,
                       let ayah = Int(key.split(separator: ":").last ?? ""),
                       let translations = v["translations"] as? [[String: Any]],
                       let text = translations.first?["text"] as? String {
                        out[ayah] = Self.cleanHtmlText(text)
                    }
                }
                let totalPages = (json["pagination"] as? [String: Any])?["total_pages"] as? Int ?? 1
                if page >= totalPages { break }
                page += 1
            }
            return out
        }
    }

    // MARK: - Tafsir (build 5)

    /// Tafsir for one ayah in the interface language, or nil when there is
    /// none. Korean has no tafsir source anywhere (checked 2026-12-05), so
    /// it always returns nil and the app shows no tafsir button for Korean.
    /// Quran.com text is Markdown-ish (## headings) — headings are stripped.
    func fetchTafsir(surahNumber: Int, ayahNumber: Int, language: AppLanguage) async -> String? {
        let surah = min(max(surahNumber, 1), 114)
        let ayah = max(ayahNumber, 1)
        switch language {
        case .korean:
            return nil
        case .urdu, .english, .bengali:
            let resourceId: Int
            switch language {
            case .urdu: resourceId = 160      // Ibn Kathir (Urdu)
            case .english: resourceId = 169   // Ibn Kathir (Abridged)
            default: resourceId = 381         // Fathul Majid (Bengali)
            }
            let url = "https://api.quran.com/api/v4/tafsirs/\(resourceId)/by_ayah/\(surah):\(ayah)"
            if let json = try? await getJSON(url),
               let tafsir = json["tafsir"] as? [String: Any],
               let text = tafsir["text"] as? String {
                let cleaned = Self.cleanHtmlText(text)
                    .replacingOccurrences(of: "(?m)^#{1,6}\\s+", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty { return cleaned }
            }
            // Bengali fallback: spa5k bengali-mokhtasar (jsDelivr 403s on
            // this package, so it comes from raw.githubusercontent.com).
            if language == .bengali {
                return await fetchSpa5kTafsir(surah: surah, ayah: ayah, slug: "bengali-mokhtasar", viaJsDelivr: false)
            }
            return nil
        case .hindi:
            return await fetchSpa5kTafsir(surah: surah, ayah: ayah, slug: "hindi-mokhtasar", viaJsDelivr: true)
        case .spanish:
            return await fetchSpa5kTafsir(surah: surah, ayah: ayah, slug: "spanish-mokhtasar", viaJsDelivr: true)
        }
    }

    /// One ayah from spa5k tafsir_api: { "text": "...", "ayah": N, "surah": N }.
    /// Plain text, no HTML. Verified live 2026-12-05 for 2:255 in all three.
    private func fetchSpa5kTafsir(surah: Int, ayah: Int, slug: String, viaJsDelivr: Bool) async -> String? {
        let base = viaJsDelivr
            ? "https://cdn.jsdelivr.net/gh/spa5k/tafsir_api@main/tafsir"
            : "https://raw.githubusercontent.com/spa5k/tafsir_api/main/tafsir"
        let url = "\(base)/\(slug)/\(surah)/\(ayah).json"
        guard let json = try? await getJSON(url),
              let text = json["text"] as? String else { return nil }
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    // MARK: - Word-by-word (build 5)

    /// One word's meaning for the tap-a-word view. The Quran.com v4 words
    /// endpoint returns per-word Uthmani text, translation and
    /// transliteration; the end-of-ayah ornament word is filtered out.
    struct WordMeaning: Hashable {
        let text: String
        let translation: String
        let transliteration: String
    }

    /// Word meanings for a whole surah, keyed by ayah number. Native word
    /// translations exist for Urdu, English, Hindi and Bengali (verified
    /// live 2026-12-05); Spanish and Korean have none, so callers must not
    /// offer word-by-word for those languages.
    func fetchWordByWord(surahNumber: Int, language: AppLanguage) async throws -> [Int: [WordMeaning]] {
        let surah = min(max(surahNumber, 1), 114)
        let langCode: String
        switch language {
        case .urdu: langCode = "ur"
        case .english: langCode = "en"
        case .hindi: langCode = "hi"
        case .bengali: langCode = "bn"
        default: throw QuranApiError.decoding("word-by-word not available for \(language.rawValue)")
        }
        let url = "https://api.quran.com/api/v4/verses/by_chapter/\(surah)?words=true&word_fields=text_uthmani,translation,transliteration&language=\(langCode)&per_page=300"
        let json = try await getJSON(url)
        guard let verses = json["verses"] as? [[String: Any]] else {
            throw QuranApiError.decoding(url)
        }
        var out: [Int: [WordMeaning]] = [:]
        for v in verses {
            guard let key = v["verse_key"] as? String,
                  let ayah = Int(key.split(separator: ":").last ?? ""),
                  let words = v["words"] as? [[String: Any]] else { continue }
            var meanings: [WordMeaning] = []
            for w in words {
                if (w["char_type_name"] as? String) == "end" { continue }
                guard let text = w["text_uthmani"] as? String, !text.isEmpty else { continue }
                let translation = (w["translation"] as? [String: Any])?["text"] as? String ?? ""
                let transliteration = (w["transliteration"] as? [String: Any])?["text"] as? String ?? ""
                meanings.append(WordMeaning(text: text, translation: translation, transliteration: transliteration))
            }
            if !meanings.isEmpty { out[ayah] = meanings }
        }
        return out
    }

    // MARK: - Full surah (selected language only, merged)

    /// Fetches Arabic + ONLY the selected language's translation and merges
    /// into AyahItems (build 5: the old bilingual fetch loaded Korean plus
    /// Urdu/English together; now one language is fetched per surah, so a
    /// language switch in the reader reloads with the new language).
    func fetchSurah(
        surahNumber: Int,
        edition: KoreanEdition,
        language: AppLanguage
    ) async throws -> [AyahItem] {
        let surah = min(max(surahNumber, 1), 114)
        async let arabic = fetchUthmaniArabic(surahNumber: surah)
        let arabicMap = try await arabic
        var translationMap: [Int: String] = [:]
        switch language {
        case .korean:
            // Korean failure fails the load (as before): a surah must never
            // silently show another language's text in place of Korean.
            translationMap = try await fetchKoreanTranslation(surahNumber: surah, edition: edition)
        case .urdu:
            translationMap = (try? await fetchUrduJalandhry(surahNumber: surah)) ?? [:]
        case .english:
            translationMap = (try? await fetchEnglishTaqiUsmani(surahNumber: surah)) ?? [:]
        case .hindi:
            translationMap = (try? await fetchHindiTranslation(surahNumber: surah)) ?? [:]
        case .spanish:
            translationMap = (try? await fetchSpanishTranslation(surahNumber: surah)) ?? [:]
        case .bengali:
            translationMap = (try? await fetchBengaliTranslation(surahNumber: surah)) ?? [:]
        }
        let info = SurahCatalog.surah(number: surah)
        let count = info?.ayahCount ?? (arabicMap.keys.max() ?? 0)
        return (1...max(count, 1)).map { ayah in
            var item = AyahItem(
                surahNumber: surah,
                ayahNumber: ayah,
                arabicUthmani: arabicMap[ayah] ?? "",
                koreanTranslation: "",
                urduTranslation: "",
                englishTranslation: "",
                translationEdition: edition.apiKey
            )
            switch language {
            case .korean: item.koreanTranslation = translationMap[ayah] ?? ""
            case .urdu: item.urduTranslation = translationMap[ayah] ?? ""
            case .english: item.englishTranslation = translationMap[ayah] ?? ""
            case .hindi: item.hindiTranslation = translationMap[ayah] ?? ""
            case .spanish: item.spanishTranslation = translationMap[ayah] ?? ""
            case .bengali: item.bengaliTranslation = translationMap[ayah] ?? ""
            }
            return item
        }
    }

    // MARK: - Verse timings (full-surah sync)

    /// Quran.com chapter recitations with segments=true, reciter 10 (Saud Al-Shuraim)
    /// as in Android fetchReciterVerseTimings. Returns timings sorted by ayah.
    func fetchReciterVerseTimings(surahNumber: Int, reciterId: Int = saudAlShuraimReciterId) async throws -> [VerseTiming] {
        let surah = min(max(surahNumber, 1), 114)
        let url = "https://api.quran.com/api/v4/chapter_recitations/\(reciterId)/\(surah)?segments=true"
        let json = try await getJSON(url)
        guard let audioFile = json["audio_file"] as? [String: Any] else { return [] }
        let raw = (audioFile["verse_timings"] as? [[String: Any]])
            ?? (audioFile["timestamps"] as? [[String: Any]])
            ?? []
        var out: [VerseTiming] = []
        for item in raw {
            let verseKey = item["verse_key"] as? String ?? ""
            let ayah = Int(verseKey.split(separator: ":").last ?? "")
                ?? item["verse_number"] as? Int
                ?? item["ayah"] as? Int
            guard let ayah, ayah > 0 else { continue }
            let fromMs: Int64? = {
                if let v = item["timestamp_from"] as? Int64 { return v }
                if let v = item["timestamp_from"] as? Int { return Int64(v) }
                if let v = item["timestamp_from"] as? Double { return Int64(v) }
                return nil
            }()
            guard let from = fromMs else { continue }
            let toMs: Int64 = {
                if let v = item["timestamp_to"] as? Int64 { return v }
                if let v = item["timestamp_to"] as? Int { return Int64(v) }
                if let v = item["timestamp_to"] as? Double { return Int64(v) }
                return from
            }()
            out.append(VerseTiming(
                surahNumber: surah, ayahNumber: ayah,
                verseKey: verseKey.isEmpty ? "\(surah):\(ayah)" : verseKey,
                timestampFromMs: max(0, from), timestampToMs: max(from, toMs)
            ))
        }
        return out.sorted { $0.ayahNumber < $1.ayahNumber }
    }

    // MARK: - Audio URL builders (same as Android companion)

    /// Full-surah "Saud + Korean" file: the user's own R2 mirror — Saud
    /// Al-Shuraim's Arabic + Zubair's own Korean translation recording
    /// (2000). It is a DIFFERENT Saud recording from quranicaudio's, so
    /// Quran.com Saud timings do not match it and must not be used.
    static func buildSurahAudioURL(surahNumber: Int) -> URL? {
        URL(string: "\(r2BaseAudioURL)/\(String(format: "%03d", min(max(surahNumber, 1), 114))).mp3")
    }


    /// Full-surah "Waheed + Korean" files from the user's Cloudflare Worker.
    /// One URL per surah; split surahs return one URL per part, in order.
    /// Files are named "001.mp3" … "114.mp3" (parts: "002_part01.mp3" …).
    static func buildAswatSurahAudioURLs(surahNumber: Int) -> [URL] {
        let surah = min(max(surahNumber, 1), 114)
        let pad = String(format: "%03d", surah)
        if let parts = waheedSplitSurahs[surah] {
            return (1...parts).compactMap { URL(string: "\(waheedBaseURL)/\(pad)_part0\($0).mp3") }
        }
        return [URL(string: "\(waheedBaseURL)/\(pad).mp3")].compactMap { $0 }
    }

    static func buildShatriEveryAyahURL(surahNumber: Int, ayahNumber: Int) -> URL? {
        URL(string: "https://everyayah.com/data/Abu_Bakr_Ash-Shaatree_128kbps/\(String(format: "%03d%03d", surahNumber, ayahNumber)).mp3")
    }

    /// Per-ayah translation-voice audio URL for the selected voice.
    /// EveryAyah folders verified live 2026-11-30 (001001.mp3 = HTTP 200):
    /// Urdu Shamshad Ali Khan, English Ibrahim Walk. (Farhat Hashmi removed in build 5.)
    static func buildTranslationVoiceURL(voice: TranslationVoice, editionKey: String, surahNumber: Int, ayahNumber: Int) -> URL? {
        switch voice {
        case .device: return nil
        case .koreanQuranEnc:
            return buildQuranEncVerseAudioURL(editionKey: editionKey, surahNumber: surahNumber, ayahNumber: ayahNumber)
        default:
            guard let folder = voice.everyAyahFolder else { return nil }
            return URL(string: "https://everyayah.com/data/\(folder)/\(String(format: "%03d%03d", surahNumber, ayahNumber)).mp3")
        }
    }

    static func buildQuranEncVerseAudioURL(editionKey: String, surahNumber: Int, ayahNumber: Int) -> URL? {
        URL(string: "https://d.quranenc.com/data/audio/\(editionKey)/\(String(format: "%03d%03d", surahNumber, ayahNumber)).mp3")
    }
}
