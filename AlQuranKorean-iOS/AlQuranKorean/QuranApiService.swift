// QuranApiService.swift
// Port of Android QuranApiService.kt — same endpoints, URLSession instead of OkHttp.
// Arabic Uthmani: Quran.com v4, fallback AlQuran Cloud. Korean: QuranEnc.
// Urdu: AlQuran Cloud ur.jalandhry. English (Mufti Taqi Usmani): fawazahmed0 quran-api
// on jsDelivr, fallback Quran.com translations. HTML/footnotes are stripped.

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
    /// Aswat Al-Islam file host (plain http only — see the ATS exception
    /// for aswatalislam.net in Info.plist).
    static let aswatBaseURL = "http://www.aswatalislam.net/data2012/Quran//Quran - Qari Waheed Zafar Qasmi with KOREAN translation"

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

    // MARK: - Full surah (bilingual, merged)

    /// Fetches Arabic + Korean + (optionally) Urdu/English and merges into AyahItems.
    func fetchBilingualSurah(
        surahNumber: Int,
        edition: KoreanEdition,
        includeUrdu: Bool,
        includeEnglish: Bool
    ) async throws -> [AyahItem] {
        let surah = min(max(surahNumber, 1), 114)
        async let arabic = fetchUthmaniArabic(surahNumber: surah)
        async let korean = fetchKoreanTranslation(surahNumber: surah, edition: edition)
        let (arabicMap, koreanMap) = try await (arabic, korean)
        var urduMap: [Int: String] = [:]
        var englishMap: [Int: String] = [:]
        if includeUrdu { urduMap = (try? await fetchUrduJalandhry(surahNumber: surah)) ?? [:] }
        if includeEnglish { englishMap = (try? await fetchEnglishTaqiUsmani(surahNumber: surah)) ?? [:] }
        let info = SurahCatalog.surah(number: surah)
        let count = info?.ayahCount ?? (arabicMap.keys.max() ?? 0)
        return (1...max(count, 1)).map { ayah in
            AyahItem(
                surahNumber: surah,
                ayahNumber: ayah,
                arabicUthmani: arabicMap[ayah] ?? "",
                koreanTranslation: koreanMap[ayah] ?? "",
                urduTranslation: urduMap[ayah] ?? "",
                englishTranslation: englishMap[ayah] ?? "",
                translationEdition: edition.apiKey
            )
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

    /// Aswat Al-Islam originals, copied exactly from the Aswat listing
    /// page (checked live 2026-12-03): Waheed Zafar Qasmi's Arabic +
    /// Zubair's own Korean translation recording (2000). All 114 surahs;
    /// only Surah 2 is split into parts. The site is plain http only —
    /// iOS blocks it unless Info.plist allows insecure loads for
    /// aswatalislam.net (see NSExceptionDomains).
    static let aswatSurahNames: [Int: [String]] = [
        1: ["The Opening"],
        2: ["The Cow_Part01", "The Cow_Part02", "The Cow_Part03", "The Cow_Part04"],
        3: ["The Family Of Imran"],
        4: ["Women"],
        5: ["The Table Spread"],
        6: ["Cattle"],
        7: ["The Heights"],
        8: ["Spoils Of War"],
        9: ["Repentance"],
        10: ["Jonah"],
        11: ["Hud"],
        12: ["Joseph"],
        13: ["The Thunder"],
        14: ["Abraham"],
        15: ["Al Hijr"],
        16: ["The Bee"],
        17: ["Children Of Israel"],
        18: ["The Cave"],
        19: ["Mary"],
        20: ["Ta Ha"],
        21: ["The Prophets"],
        22: ["Pilgrimage"],
        23: ["The Believers"],
        24: ["Light"],
        25: ["Thr Criterion"],
        26: ["The Poets"],
        27: ["The Ant"],
        28: ["The Story"],
        29: ["The Spider"],
        30: ["The Romans"],
        31: ["Luqman"],
        32: ["The Prostration"],
        33: ["The Clans"],
        34: ["Saba"],
        35: ["The Angels"],
        36: ["Ya Sin"],
        37: ["Who Set Ranks"],
        38: ["Sad"],
        39: ["The Troops"],
        40: ["The Believer"],
        41: ["Fusilat"],
        42: ["Counsel"],
        43: ["Ornaments Of Gold"],
        44: ["Smoke"],
        45: ["Crouching"],
        46: ["Wind Curved Sandhills"],
        47: ["Muhammad"],
        48: ["Victory"],
        49: ["Private Apartments"],
        50: ["Qaf"],
        51: ["The Winnowing Winds"],
        52: ["The Mount"],
        53: ["The Star"],
        54: ["The Moon"],
        55: ["The Beneficent"],
        56: ["The Event"],
        57: ["Iron"],
        58: ["She That Disputeth"],
        59: ["Exile"],
        60: ["She That Is To Be Examined"],
        61: ["The Ranks"],
        62: ["The Congregation"],
        63: ["The Hypocrites"],
        64: ["Mutual Disillusion"],
        65: ["Divorce"],
        66: ["Banning"],
        67: ["The Sovereignty"],
        68: ["The Pen"],
        69: ["The Reality"],
        70: ["The Ascending Stairways"],
        71: ["Noah"],
        72: ["The Jinn"],
        73: ["The Enshrouded One"],
        74: ["The Cloaked One"],
        75: ["The Rising Of The Dead"],
        76: ["Time Or Man"],
        77: ["Emissaries"],
        78: ["The Tidings"],
        79: ["Those Who Drag Forth"],
        80: ["He Frowned"],
        81: ["The Overthrowing"],
        82: ["The Cleaving"],
        83: ["Defrauding"],
        84: ["The Sundering"],
        85: ["The Mansions Of The Stars"],
        86: ["The Morning Stars"],
        87: ["The Most High"],
        88: ["The Overwhelming"],
        89: ["The Dawn"],
        90: ["The City"],
        91: ["The Sun"],
        92: ["The Night"],
        93: ["The Morning Hours"],
        94: ["Solace"],
        95: ["The Fig"],
        96: ["The Clot"],
        97: ["Power"],
        98: ["The Clear Proof"],
        99: ["The Earthquake"],
        100: ["The Coursers"],
        101: ["The Calamity"],
        102: ["Rivalry In Worldly Increase"],
        103: ["The Declining Day"],
        104: ["The Traducer"],
        105: ["The Elephant"],
        106: ["Winter Of Qureysh"],
        107: ["Small Kindness"],
        108: ["Abundance"],
        109: ["The Disbelievers"],
        110: ["Succour"],
        111: ["Palm Fiber"],
        112: ["The Unity"],
        113: ["The Daybreak"],
        114: ["Man Kind"],
    ]

    /// Full-surah "Waheed + Korean" files: the Aswat Al-Islam originals
    /// (Waheed Zafar Qasmi's Arabic + the same Korean recording). One URL
    /// per surah — four for Surah 2, which Aswat splits into parts.
    /// Filenames contain spaces, so they are percent-encoded here.
    static func buildAswatSurahAudioURLs(surahNumber: Int) -> [URL] {
        let surah = min(max(surahNumber, 1), 114)
        return (aswatSurahNames[surah] ?? []).compactMap { name in
            let file = "Quran Korean - Qari Waheed Zafar Qasmi - Surah \(String(format: "%03d", surah)) \(name) (quran.or.kr).mp3"
            let raw = "\(aswatBaseURL)/\(file)"
            return URL(string: raw.replacingOccurrences(of: " ", with: "%20"))
        }
    }

    static func buildShatriEveryAyahURL(surahNumber: Int, ayahNumber: Int) -> URL? {
        URL(string: "https://everyayah.com/data/Abu_Bakr_Ash-Shaatree_128kbps/\(String(format: "%03d%03d", surahNumber, ayahNumber)).mp3")
    }

    /// Per-ayah translation-voice audio URL for the selected voice.
    /// EveryAyah folders verified live 2026-11-30 (001001.mp3 = HTTP 200):
    /// Urdu Shamshad Ali Khan, Urdu Farhat Hashmi, English Ibrahim Walk.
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
