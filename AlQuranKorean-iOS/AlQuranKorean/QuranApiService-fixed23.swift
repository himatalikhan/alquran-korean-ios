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

    // MARK: - Korean (QuranEnc)

    func fetchKoreanTranslation(surahNumber: Int, edition: KoreanEdition) async throws -> [Int: String] {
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
        if let result = json["result"] as? [[String: Any]] {
            for item in result {
                guard let text = item["translation"] as? String else { continue }
                if let aya = item["aya"] as? String, let ayah = Int(aya) {
                    out[ayah] = Self.cleanHtmlText(text)
                } else if let aya = item["aya"] as? Int {
                    out[aya] = Self.cleanHtmlText(text)
                } else if let id = item["id"] as? String, let ayah = Int(id) {
                    out[ayah] = Self.cleanHtmlText(text)
                } else if let id = item["id"] as? Int {
                    out[id] = Self.cleanHtmlText(text)
                }
            }
        }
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

    /// Saud Al-Shuraim full-surah MP3 (quranicaudio, verified live 2026-11-30).
    /// The R2 bucket file is the Waheed Zafar Qasmi Korean recording, so Saud
    /// must NOT use it — its timings would not match the audio.
    static func buildSaudSurahAudioURL(surahNumber: Int) -> URL? {
        URL(string: "https://download.quranicaudio.com/qdc/saud_ash-shuraym/murattal/\(String(format: "%03d", surahNumber)).mp3")
    }

    static func buildSurahAudioURL(surahNumber: Int) -> URL? {
        URL(string: "\(r2BaseAudioURL)/\(String(format: "%03d", min(max(surahNumber, 1), 114))).mp3")
    }

    /// Same URL serves both the user's own Korean audio (Aswat, Waheed Zafar Qasmi)
    /// and the Saud Al-Shuraim full-surah stream in the Android build.
    static func buildSaudAlShuraimSurahURL(surahNumber: Int) -> URL? {
        buildSurahAudioURL(surahNumber: surahNumber)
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
