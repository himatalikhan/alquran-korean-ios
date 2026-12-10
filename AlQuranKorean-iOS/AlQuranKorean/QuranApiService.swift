// QuranApiService.swift
// Port of Android QuranApiService.kt — same endpoints, URLSession instead of OkHttp.
// Arabic Uthmani: Quran.com v4, fallback AlQuran Cloud. Korean: QuranEnc.
// Urdu: AlQuran Cloud ur.jalandhry. English: Mufti Taqi Usmani by default
// (fawazahmed0 quran-api on jsDelivr, fallback Quran.com translations);
// the other 17 English editions are AlQuran Cloud identifiers
// (en.sahih, en.yusufali, … — verified live 2026-12-08). HTML/footnotes
// are stripped, except Saheeh International footnote markers, which are
// parsed into per-ayah footnote lists (Quran.com resource 20).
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
    /// Ayah-by-ayah Korean translation audio on the user's own Cloudflare
    /// Worker (korean-ayahs.himatali.workers.dev), serving the R2 bucket
    /// (the 6,236 verified clips, split 2026-12-08). Files are named
    /// "001001.mp3" … "114006.mp3" — 6 digits, no underscore. Verified
    /// live 2026-12-08: the Worker lists all 6,236 files and sampled
    /// clips match the local files byte for byte (including the trimmed
    /// 015001 and the rebuilt 038057 / 080008). NOTE: the plain R2 public
    /// URL (pub-…r2.dev/korean_ayahs/) also serves these files now
    /// (verified live 2026-12-10: HTTP 200, byte-identical to the Worker
    /// file) — but the Worker URL stays the primary source per the
    /// user's decision; use this Worker URL, not the R2 URL.
    static let koreanAyahAudioBaseURL = "https://korean-ayahs.himatali.workers.dev"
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

    private func getString(_ urlString: String, timeout: TimeInterval? = nil) async throws -> String {
        guard let url = URL(string: urlString) else { throw QuranApiError.invalidURL(urlString) }
        var request = URLRequest(url: url)
        // Build 11 (C25): a per-request timeout overrides the session's
        // 30 s default, so a slow source fails fast instead of stalling
        // the reader for the full timeout.
        if let timeout { request.timeoutInterval = timeout }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw QuranApiError.decoding(urlString) }
        guard (200..<300).contains(http.statusCode) else { throw QuranApiError.httpStatus(http.statusCode, urlString) }
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
            throw QuranApiError.emptyBody(urlString)
        }
        return text
    }

    private func getJSON(_ urlString: String, timeout: TimeInterval? = nil) async throws -> [String: Any] {
        let text = try await getString(urlString, timeout: timeout)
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
        // NSRegularExpression with .dotMatchesLineSeparators: a multi-line
        // <sup>…</sup> block must still match (m-Q4 cold audit: without it
        // the regex stopped at the first newline and the footnote text
        // leaked into the ayah). NOTE: .dotMatchesLineSeparators belongs
        // to NSRegularExpression.Options, not String.CompareOptions, so it
        // cannot be passed to replacingOccurrences — the fix-round code
        // did exactly that and the archive build failed on it.
        if let supRegex = try? NSRegularExpression(pattern: "<sup[^>]*>.*?</sup>", options: [.caseInsensitive, .dotMatchesLineSeparators]) {
            text = supRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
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

    /// Ayah number from a Quran.com `verse_key` ("surah:ayah"). Requires
    /// exactly two components and the first to equal the requested surah
    /// (m-Q2 cold audit): a bare number, a malformed key, or a key from
    /// another surah must never be keyed into this surah's map.
    private static func ayahNumber(fromVerseKey key: String, surah: Int) -> Int? {
        let parts = key.split(separator: ":")
        guard parts.count == 2, Int(parts[0]) == surah, let ayah = Int(parts[1]), ayah > 0 else { return nil }
        return ayah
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
                       let ayah = Self.ayahNumber(fromVerseKey: key, surah: surah),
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
            // M-Q2 cold audit: an empty (or partial) fallback map used to
            // be returned as success and rendered a blank surah.
            guard out.count == ayahs.count else { throw QuranApiError.decoding(url) }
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
    /// Returns the map plus the edition that actually supplied it
    /// (M-Q3 cold audit): the caller must cache under the supplying
    /// edition's key, not the requested one — otherwise Hamid text
    /// served as a Rowwad fallback would be stored as "Rowwad".
    func fetchKoreanTranslation(surahNumber: Int, edition: KoreanEdition) async throws -> ([Int: String], KoreanEdition) {
        // Build 11 (C25): each source gets ~10 s, so a slow connection
        // fails fast — three sources ≈ 30 s worst case, not ~90 s of
        // silence before the reader shows a load error.
        let count = SurahCatalog.surah(number: surahNumber)?.ayahCount ?? 286
        // X2 — a partial map no longer rejects the whole surah: the
        // missing ayahs are filled from the next source, so the reader
        // never sees a partial map (a missing ayah would render blank —
        // fetchSurah uses `translationMap[ayah] ?? ""`). An EMPTY source
        // still throws and falls through — that is what skips Rowwad's
        // empty surahs 14–35. Failover behaviour is preserved; the map is
        // cached under the requested edition (M-Q3), so a handful of
        // ayahs may be fallback-edition text — the alternative (dropping
        // the whole surah's edition for one blank verse) is worse.
        let other: KoreanEdition = edition == .rowwad ? .hamid : .rowwad
        if var map = try? await fetchKoreanQuranEnc(surahNumber: surahNumber, edition: edition, timeout: 10) {
            if map.count < count {
                if let fill = try? await fetchKoreanQuranEnc(surahNumber: surahNumber, edition: other, timeout: 10) {
                    for (k, v) in fill where map[k] == nil { map[k] = v }
                }
                if map.count < count,
                   let fill = try? await fetchKoreanAlQuranCloud(surahNumber: surahNumber, timeout: 10) {
                    for (k, v) in fill where map[k] == nil { map[k] = v }
                }
            }
            return (map, edition)
        }
        if var map = try? await fetchKoreanQuranEnc(surahNumber: surahNumber, edition: other, timeout: 10) {
            if map.count < count,
               let fill = try? await fetchKoreanAlQuranCloud(surahNumber: surahNumber, timeout: 10) {
                for (k, v) in fill where map[k] == nil { map[k] = v }
            }
            return (map, other)
        }
        // AlQuran Cloud ko.korean is the same Hamid Choi text.
        return (try await fetchKoreanAlQuranCloud(surahNumber: surahNumber, timeout: 10), .hamid)
    }

    /// One QuranEnc edition. Throws when the result is empty or
    /// incomplete, so the caller falls through to the next source.
    private func fetchKoreanQuranEnc(surahNumber: Int, edition: KoreanEdition, timeout: TimeInterval = 10) async throws -> [Int: String] {
        let surah = min(max(surahNumber, 1), 114)
        let url = "https://quranenc.com/api/v1/translation/sura/\(edition.apiKey)/\(surah)"
        let json = try await getJSON(url, timeout: timeout)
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
            }
            // M-Q1 cold audit: NO "id" fallback here. "id" is the global
            // verse number (surah 2 starts at id 8), so keying on it
            // silently shifted every ayah and the count guard still
            // passed. An item without a parseable "aya" is skipped, so
            // the count guard below throws and the next source is tried.
        }
        // X2 — empty counts as failure (this is what skips Rowwad's empty
        // surahs 14–35): the caller falls through to the next source. A
        // PARTIAL map is returned, not thrown: the caller fills the
        // missing ayahs from the next source, so the reader never sees a
        // partial map (a missing ayah would render blank).
        guard !out.isEmpty else { throw QuranApiError.decoding(url) }
        return out
    }

    /// Last-resort Korean text: AlQuran Cloud ko.korean edition.
    /// Same shape as the Urdu fetch below.
    private func fetchKoreanAlQuranCloud(surahNumber: Int, timeout: TimeInterval = 10) async throws -> [Int: String] {
        let surah = min(max(surahNumber, 1), 114)
        let url = "https://api.alquran.cloud/v1/surah/\(surah)/ko.korean"
        let json = try await getJSON(url, timeout: timeout)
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
        // M-Q2 cold audit: an empty/partial map must throw, not render
        // a blank surah as success.
        guard out.count == ayahs.count else { throw QuranApiError.decoding(url) }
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
        // M-Q2 cold audit: an empty/partial map must throw, not render
        // a blank surah as success. (Covers Hindi/Spanish/Bengali and
        // transliteration, which all share this helper.)
        guard out.count == ayahs.count else { throw QuranApiError.decoding(url) }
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

    // MARK: - English (Mufti Taqi Usmani, default)

    /// English text for a surah in the selected edition (build 8).
    /// Taqi Usmani (the default) is NOT on AlQuran Cloud: it comes from
    /// fawazahmed0 via jsDelivr with a Quran.com fallback (the build-7
    /// path, unchanged). Every other edition is fetched from AlQuran
    /// Cloud by its identifier (en.sahih, en.yusufali, …).
    func fetchEnglishTranslation(surahNumber: Int, edition: EnglishEdition) async throws -> [Int: String] {
        if edition == .taqiUsmani {
            return try await fetchEnglishTaqiUsmani(surahNumber: surahNumber)
        }
        guard let identifier = edition.alQuranCloudIdentifier else {
            throw QuranApiError.decoding("no AlQuran Cloud identifier for \(edition.rawValue)")
        }
        return try await fetchAlQuranCloudTranslation(surahNumber: surahNumber, edition: identifier)
    }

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
            // m-Q5 cold audit: silently dropping the verses that fail
            // the Latin check left gaps with no error. If at least 90%
            // of the verses are valid, return the whole map (a bad verse
            // shows as-is rather than vanishing); if more than 10% fail,
            // the data is untrustworthy — throw so the Quran.com
            // fallback below is tried.
            guard !out.isEmpty else { throw QuranApiError.decoding(url) }
            let validCount = out.values.filter { Self.isValidEnglishTranslation($0) }.count
            guard validCount * 10 >= out.count * 9 else { throw QuranApiError.decoding(url) }
            return out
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
                       let ayah = Self.ayahNumber(fromVerseKey: key, surah: surah),
                       let translations = v["translations"] as? [[String: Any]],
                       let text = translations.first?["text"] as? String {
                        out[ayah] = Self.cleanHtmlText(text)
                    }
                }
                let totalPages = (json["pagination"] as? [String: Any])?["total_pages"] as? Int ?? 1
                if page >= totalPages { break }
                page += 1
            }
            // M-Q2 cold audit: an empty fallback map must throw, not
            // render a blank surah as success.
            guard !out.isEmpty else { throw QuranApiError.decoding("quran.com translations \(tid) chapter \(surah)") }
            return out
        }
    }

    // MARK: - Footnotes (build 8, Quran.com Saheeh International only)

    /// Parses `<sup foot_note=ID>N</sup>` markers out of a raw Quran.com
    /// translation string. Returns the text with the markers removed
    /// (still HTML-cleaned afterwards) plus the markers in order as
    /// (display number, Quran.com footnote id). The number comes from
    /// the tag body, NOT the id: in one ayah the ids run one way and
    /// the numbers the other (2:255: ids 196031…196026, numbers 1…6).
    /// The attribute may be quoted or unquoted; other `<sup>` tags
    /// without a foot_note id are dropped without a marker.
    static func extractFootnoteMarkers(from raw: String) -> (text: String, markers: [(number: Int, id: Int)]) {
        let pattern = "<sup[^>]*foot_note=[\"']?(\\d+)[\"']?[^>]*>(\\d+)</sup>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return (Self.cleanHtmlText(raw), [])
        }
        let range = NSRange(raw.startIndex..., in: raw)
        var markers: [(number: Int, id: Int)] = []
        for match in regex.matches(in: raw, range: range) {
            guard match.numberOfRanges == 3,
                  let idRange = Range(match.range(at: 1), in: raw),
                  let numberRange = Range(match.range(at: 2), in: raw),
                  let id = Int(raw[idRange]),
                  let number = Int(raw[numberRange]) else { continue }
            markers.append((number: number, id: id))
        }
        let stripped = regex.stringByReplacingMatches(in: raw, range: range, withTemplate: "")
        return (Self.cleanHtmlText(stripped), markers)
    }

    /// Footnote markers for a whole surah, keyed by ayah number — one
    /// Quran.com call (`verses/by_chapter` with translations=20,
    /// per_page=300 covers every surah: the longest, Surah 2, has 286
    /// verses). Best-effort: any failure returns [:] and the surah
    /// simply shows no footnote numbers. Only Saheeh International
    /// (resource 20) is used — verified live 2026-12-08: 79 of 286
    /// verses in Surah 2 carry markers; the AlQuran Cloud editions
    /// (including en.sahih) and Taqi Usmani carry none.
    /// `timeout` is short (8 s, M-Q4 cold audit): this fetch is
    /// best-effort and must never stall the surah load for 30 s.
    func fetchSahihFootnoteMarkers(surahNumber: Int, timeout: TimeInterval = 8) async -> [Int: [Footnote]] {
        let surah = min(max(surahNumber, 1), 114)
        let url = "https://api.quran.com/api/v4/verses/by_chapter/\(surah)?translations=20&per_page=300"
        guard let json = try? await getJSON(url, timeout: timeout),
              let verses = json["verses"] as? [[String: Any]] else { return [:] }
        var out: [Int: [Footnote]] = [:]
        for v in verses {
            guard let key = v["verse_key"] as? String,
                  let ayah = Self.ayahNumber(fromVerseKey: key, surah: surah),
                  let translations = v["translations"] as? [[String: Any]],
                  let text = translations.first?["text"] as? String else { continue }
            let (_, markers) = Self.extractFootnoteMarkers(from: text)
            guard !markers.isEmpty else { continue }
            out[ayah] = markers.map { Footnote(id: $0.id, number: $0.number, text: "") }
        }
        return out
    }

    /// Footnote text for one Quran.com foot_note id, or nil when it
    /// cannot be fetched. Endpoint verified live 2026-12-08:
    /// `/api/v4/foot_notes/{id}` (plural, underscore) — the singular
    /// `/api/v4/footnotes/{id}` is a 404. Response shape:
    /// `{ "foot_note": { "id": N, "text": "...", "language_name": "english" } }`.
    /// Text is fetched on tap (not at surah load) so a surah with many
    /// footnotes costs one extra call, not one per footnote.
    func fetchFootnoteText(id: Int) async -> String? {
        // m-Q3 cold audit: an id of 0 or below can never be a real
        // Quran.com foot_note id — don't even send the request.
        guard id > 0 else { return nil }
        let url = "https://api.quran.com/api/v4/foot_notes/\(id)"
        guard let json = try? await getJSON(url),
              let note = json["foot_note"] as? [String: Any],
              let text = note["text"] as? String else { return nil }
        let cleaned = Self.cleanHtmlText(text)
        return cleaned.isEmpty ? nil : cleaned
    }

    // MARK: - Tafsir (build 5)

    /// Tafsir for one ayah in the interface language, or nil when there is
    /// none. Korean has no tafsir source anywhere (checked 2026-12-05), so
    /// it always returns nil and the app shows no tafsir button for Korean.
    /// Quran.com text is Markdown-ish (## headings) — headings are stripped.
    func fetchTafsir(surahNumber: Int, ayahNumber: Int, language: AppLanguage) async -> String? {
        let surah = min(max(surahNumber, 1), 114)
        // m-Q3 cold audit: clamp to the surah's ayah count (a stale
        // saved ayah must not build a URL for a verse that doesn't
        // exist); unknown surah falls back to 286, the longest surah.
        let ayahCount = SurahCatalog.surah(number: surah)?.ayahCount ?? 286
        let ayah = min(max(ayahNumber, 1), ayahCount)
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
                  let ayah = Self.ayahNumber(fromVerseKey: key, surah: surah),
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
        // M-Q2 cold audit: an empty map must throw, not succeed with
        // no word meanings at all.
        guard !out.isEmpty else { throw QuranApiError.decoding(url) }
        return out
    }

    // MARK: - Translation text cache (build 11, C25)

    /// On-disk cache for fetched translation text, one file per
    /// surah + language + edition, under the caches directory (the
    /// system may purge it under storage pressure; a miss just
    /// refetches). A cached surah is served before the network fetch,
    /// so a previously read surah opens offline and a slow connection
    /// shows text at once instead of waiting out the network timeouts;
    /// a successful fetch refreshes the stored file.
    private static func translationCacheDirectory() -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("translation-cache", isDirectory: true)
    }

    private static func translationCacheEditionKey(language: AppLanguage, koreanEdition: KoreanEdition, englishEdition: EnglishEdition) -> String {
        switch language {
        case .korean: return koreanEdition.apiKey
        case .english: return englishEdition.rawValue
        default: return language.rawValue
        }
    }

    private func translationCacheURL(surah: Int, language: AppLanguage, editionKey: String) -> URL? {
        Self.translationCacheDirectory()?
            .appendingPathComponent("\(language.rawValue)-\(editionKey)-\(String(format: "%03d", surah)).json")
    }

    /// Cache TTL: 30 days (m-Q6 cold audit). The age is the cache
    /// file's modification date, so no new file format is needed — a
    /// successful fetch (or background refresh) rewrites the file and
    /// resets the clock. An entry older than 30 days is treated as a
    /// miss and refetched from the network instead of serving stale
    /// text indefinitely while offline.
    private static let translationCacheTTL: TimeInterval = 30 * 24 * 60 * 60

    private func cachedTranslation(surah: Int, language: AppLanguage, editionKey: String) -> [Int: String]? {
        guard let url = translationCacheURL(surah: surah, language: language, editionKey: editionKey),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attrs[.modificationDate] as? Date,
              Date().timeIntervalSince(modified) <= Self.translationCacheTTL,
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return nil }
        var out: [Int: String] = [:]
        for (key, value) in obj {
            if let ayah = Int(key) { out[ayah] = value }
        }
        return out.isEmpty ? nil : out
    }

    private func saveCachedTranslation(_ map: [Int: String], surah: Int, language: AppLanguage, editionKey: String) {
        guard !map.isEmpty,
              let url = translationCacheURL(surah: surah, language: language, editionKey: editionKey),
              let dir = Self.translationCacheDirectory() else { return }
        let obj = Dictionary(uniqueKeysWithValues: map.map { (String($0.key), $0.value) })
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic])
    }

    /// Network-only translation fetch for one surah (no cache). Throws
    /// on failure for EVERY language (build 11, C25): a failed
    /// translation used to be swallowed to empty strings for non-Korean
    /// languages, so the surah loaded Arabic-only with no error shown.
    /// The reader already shows its error screen + Retry when
    /// fetchSurah throws (ReaderScreen.load(), first load).
    /// Returns the map plus the edition key that actually supplied the
    /// text (M-Q3 cold audit): for Korean this is the fallback
    /// edition's key when the requested one failed; for other languages
    /// it is the requested edition's key. The caller caches under
    /// this key, never under the requested one.
    private func fetchTranslationFromNetwork(
        surahNumber: Int,
        edition: KoreanEdition,
        language: AppLanguage,
        englishEdition: EnglishEdition
    ) async throws -> ([Int: String], String) {
        let surah = min(max(surahNumber, 1), 114)
        let requestedKey = Self.translationCacheEditionKey(language: language, koreanEdition: edition, englishEdition: englishEdition)
        switch language {
        case .korean:
            // Korean failure fails the load (as before): a surah must never
            // silently show another language's text in place of Korean.
            let (map, supplying) = try await fetchKoreanTranslation(surahNumber: surah, edition: edition)
            return (map, supplying.apiKey)
        case .urdu:
            return (try await fetchUrduJalandhry(surahNumber: surah), requestedKey)
        case .english:
            return (try await fetchEnglishTranslation(surahNumber: surah, edition: englishEdition), requestedKey)
        case .hindi:
            return (try await fetchHindiTranslation(surahNumber: surah), requestedKey)
        case .spanish:
            return (try await fetchSpanishTranslation(surahNumber: surah), requestedKey)
        case .bengali:
            return (try await fetchBengaliTranslation(surahNumber: surah), requestedKey)
        }
    }

    // MARK: - Full surah (selected language only, merged)

    /// Fetches Arabic + ONLY the selected language's translation and merges
    /// into AyahItems (build 5: the old bilingual fetch loaded Korean plus
    /// Urdu/English together; now one language is fetched per surah, so a
    /// language switch in the reader reloads with the new language).
    /// `englishEdition` defaults to Taqi Usmani so existing call sites
    /// compile unchanged; the merge step passes
    /// `settings.englishEdition`. Footnote markers are attached only for
    /// English + Saheeh International (the one edition with footnotes);
    /// the marker fetch is best-effort and never fails the surah load.
    /// Translation text is cached on disk per surah + language + edition
    /// (build 11, C25): a cached surah serves at once and refreshes in
    /// the background; a cache miss fetches from the network and saves.
    /// A Korean fallback is cached under the edition that actually
    /// supplied it, not the requested one (M-Q3 cold audit).
    func fetchSurah(
        surahNumber: Int,
        edition: KoreanEdition,
        language: AppLanguage,
        englishEdition: EnglishEdition = .taqiUsmani
    ) async throws -> [AyahItem] {
        let surah = min(max(surahNumber, 1), 114)
        let editionKey = Self.translationCacheEditionKey(language: language, koreanEdition: edition, englishEdition: englishEdition)
        // M-Q4 cold audit: Arabic and translation used to load strictly
        // one after the other, and the footnote fetch after them — up
        // to ~90 s worst case before the reader showed text or an
        // error. All three now start together: Arabic and translation
        // in parallel, and the footnote fetch alongside them with a
        // short 8 s timeout. The footnote fetch still never fails the
        // load — it returns [:] on any failure, and a footnote error
        // only ever means "no footnote numbers", never an error screen.
        async let arabic = fetchUthmaniArabic(surahNumber: surah)
        async let footnotes: [Int: [Footnote]] = (language == .english && englishEdition == .sahih)
            ? await fetchSahihFootnoteMarkers(surahNumber: surah)
            : [:]
        let translationMap: [Int: String]
        let supplyingEditionKey: String
        if let cached = cachedTranslation(surah: surah, language: language, editionKey: editionKey) {
            // Serve the cached text at once; refresh it in the
            // background for the next open (a failed refresh leaves
            // the stored file untouched).
            translationMap = cached
            supplyingEditionKey = editionKey
            Task {
                if let (fresh, freshKey) = try? await QuranApiService.shared.fetchTranslationFromNetwork(surahNumber: surah, edition: edition, language: language, englishEdition: englishEdition) {
                    QuranApiService.shared.saveCachedTranslation(fresh, surah: surah, language: language, editionKey: freshKey)
                }
            }
        } else {
            let (map, key) = try await fetchTranslationFromNetwork(surahNumber: surah, edition: edition, language: language, englishEdition: englishEdition)
            translationMap = map
            supplyingEditionKey = key
            // M-Q3 cold audit: cache under the edition that actually
            // supplied the text (a Korean fallback must not be stored
            // as the requested edition).
            saveCachedTranslation(translationMap, surah: surah, language: language, editionKey: supplyingEditionKey)
        }
        let arabicMap = try await arabic
        // Footnotes (build 8): only Quran.com's Saheeh International
        // carries numbered footnotes. One extra call per surah load;
        // the showFootnotes toggle gates display, not this fetch.
        let footnoteMap = await footnotes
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
            if let notes = footnoteMap[ayah] { item.footnoteList = notes }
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
        // m-Q7 cold audit: a missing audio_file used to return [] and
        // the caller could not tell "no timings" from "bad response".
        // Throw instead — the caller (AudioService.playChapterSync)
        // already treats a throw the same way (empty timings → sync
        // unavailable error), so this only makes the failure explicit.
        guard let audioFile = json["audio_file"] as? [String: Any] else { throw QuranApiError.decoding(url) }
        let raw = (audioFile["verse_timings"] as? [[String: Any]])
            ?? (audioFile["timestamps"] as? [[String: Any]])
            ?? []
        var out: [VerseTiming] = []
        for item in raw {
            let verseKey = item["verse_key"] as? String ?? ""
            let ayah = (verseKey.isEmpty ? nil : Self.ayahNumber(fromVerseKey: verseKey, surah: surah))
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

    /// Validated surah/ayah for the per-ayah audio URL builders (m-Q1
    /// cold audit): surah 1…114 and ayah ≥ 1, else nil — the same rule
    /// buildSurahAudioURL and buildAswatSurahAudioURLs already apply.
    /// (Ayah has no upper bound here: the per-surah count needs the
    /// catalog, and callers clamp against it.)
    private static func validAyahURL(surahNumber: Int, ayahNumber: Int) -> (surah: Int, ayah: Int)? {
        guard (1...114).contains(surahNumber), ayahNumber >= 1 else { return nil }
        return (surahNumber, ayahNumber)
    }

    static func buildShatriEveryAyahURL(surahNumber: Int, ayahNumber: Int) -> URL? {
        guard let (surah, ayah) = validAyahURL(surahNumber: surahNumber, ayahNumber: ayahNumber) else { return nil }
        return URL(string: "https://everyayah.com/data/Abu_Bakr_Ash-Shaatree_128kbps/\(String(format: "%03d%03d", surah, ayah)).mp3")
    }

    /// Per-ayah Korean translation audio from the user's Cloudflare
    /// Worker (korean-ayahs.himatali.workers.dev — NOT the plain R2
    /// URL, which is not the primary source): "001001.mp3" for Surah 1,
    /// Ayah 1 — 6-digit zero-padded, no underscore. Used by the Shatri +
    /// Korean verse-sync mode (AudioService.playKoreanAyahAudio).
    static func buildKoreanAyahAudioURL(surahNumber: Int, ayahNumber: Int) -> URL? {
        guard let (surah, ayah) = validAyahURL(surahNumber: surahNumber, ayahNumber: ayahNumber) else { return nil }
        return URL(string: "\(koreanAyahAudioBaseURL)/\(String(format: "%03d%03d", surah, ayah)).mp3")
    }

    /// Per-ayah translation-voice audio URL for the selected voice.
    /// EveryAyah folders verified live 2026-11-30 (001001.mp3 = HTTP 200):
    /// Urdu Shamshad Ali Khan, English Ibrahim Walk. (Farhat Hashmi removed in build 5.)
    static func buildTranslationVoiceURL(voice: TranslationVoice, editionKey: String, surahNumber: Int, ayahNumber: Int) -> URL? {
        guard let (surah, ayah) = validAyahURL(surahNumber: surahNumber, ayahNumber: ayahNumber) else { return nil }
        switch voice {
        case .device: return nil
        case .koreanQuranEnc:
            return buildQuranEncVerseAudioURL(editionKey: editionKey, surahNumber: surah, ayahNumber: ayah)
        case .koreanRecorded:
            // Build 11 (B2): recorded Korean translation audio from the
            // Cloudflare Worker — the same clips as the recitation mode.
            return buildKoreanAyahAudioURL(surahNumber: surah, ayahNumber: ayah)
        default:
            guard let folder = voice.everyAyahFolder else { return nil }
            return URL(string: "https://everyayah.com/data/\(folder)/\(String(format: "%03d%03d", surah, ayah)).mp3")
        }
    }

    static func buildQuranEncVerseAudioURL(editionKey: String, surahNumber: Int, ayahNumber: Int) -> URL? {
        guard let (surah, ayah) = validAyahURL(surahNumber: surahNumber, ayahNumber: ayahNumber) else { return nil }
        return URL(string: "https://d.quranenc.com/data/audio/\(editionKey)/\(String(format: "%03d%03d", surah, ayah)).mp3")
    }
}
