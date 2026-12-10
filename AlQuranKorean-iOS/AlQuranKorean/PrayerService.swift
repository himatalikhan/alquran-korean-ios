// PrayerService.swift
// Port of Android PrayerQiblaCalculator (batoulapps Adhan library -> Aladhan API,
// because iOS has no bundled Adhan library and the task specifies Aladhan).
// Qibla bearing uses the same great-circle formula as Android.

import Foundation

struct AladhanTimings: Decodable {
    struct Data: Decodable {
        struct Timings: Decodable {
            let Fajr: String?
            let Sunrise: String?
            let Dhuhr: String?
            let Asr: String?
            let Maghrib: String?
            let Isha: String?
        }
        struct Meta: Decodable {
            let timezone: String?
        }
        struct DateInfo: Decodable {
            struct Gregorian: Decodable {
                let date: String?
            }
            let gregorian: Gregorian?
        }
        let timings: Timings?
        let meta: Meta?
        let date: DateInfo?
    }
    let data: Data
}

/// Prayer times for one day, together with the timezone they belong to.
/// The city timezone must travel with the rows: PrayerView formats the
/// displayed clock times in this zone, never in the device zone (M-P5).
struct PrayerTimingsResult {
    let rows: [PrayerTimeRow]
    /// The city's timezone from Aladhan `meta.timezone`; the device zone
    /// only when that was missing/invalid (see `isDeviceTimeFallback`).
    let timeZone: TimeZone
    /// True when `meta.timezone` was missing/invalid and the device zone
    /// was used instead — the UI must say so, never silently (M-P2).
    let isDeviceTimeFallback: Bool
    /// True when the marked-next row is tomorrow's Fajr (M-P3).
    let nextIsTomorrow: Bool
}

final class PrayerService {
    static let shared = PrayerService()
    private let session = URLSession.shared

    // Kaaba, as in Android PrayerQiblaCalculator.
    private static let kaabaLat = 21.4225
    private static let kaabaLon = 39.8262

    /// Great-circle initial bearing toward the Kaaba, degrees clockwise from True North.
    static func qiblaBearing(latitude: Double, longitude: Double) -> Double {
        let phi1 = latitude * .pi / 180
        let phi2 = kaabaLat * .pi / 180
        let dLambda = (kaabaLon - longitude) * .pi / 180
        let y = sin(dLambda)
        let x = cos(phi1) * tan(phi2) - sin(phi1) * cos(dLambda)
        var deg = atan2(y, x) * 180 / .pi
        deg = (deg.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return deg
    }

    /// True when the given point is effectively at the Kaaba (within ~0.5 km),
    /// where a bearing is undefined — `atan2(0, 0)` would return an arbitrary 0°.
    /// The bearing formula itself is unchanged and verified correct (m-P3).
    static func isAtKaaba(latitude: Double, longitude: Double) -> Bool {
        let phi1 = latitude * .pi / 180
        let phi2 = kaabaLat * .pi / 180
        let dPhi = (kaabaLat - latitude) * .pi / 180
        let dLambda = (kaabaLon - longitude) * .pi / 180
        let a = sin(dPhi / 2) * sin(dPhi / 2)
            + cos(phi1) * cos(phi2) * sin(dLambda / 2) * sin(dLambda / 2)
        let distanceKm = 6371 * 2 * atan2(sqrt(a), sqrt(1 - a))
        return distanceKm < 0.5
    }

    static func cardinalDirection(degrees: Double) -> String {
        let dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        // Normalised first so a negative input cannot index out of bounds (m-P4).
        let idx = ((Int((degrees / 45).rounded()) % 8) + 8) % 8
        return dirs[idx]
    }

    /// Aladhan timings for today: method 3 (Muslim World League) is the Android default.
    func fetchTodayTimings(city: PrayerCityPreset, method: PrayerCalculationMethod, asrMethod: AsrJuristicMethod) async throws -> PrayerTimingsResult {
        // C2: the city zone is only known after the first response, so the
        // first request uses the device date; after decoding, the city's
        // current date is compared and the request is re-fetched once with
        // the city date if they differ. The normal same-day path is
        // untouched (no second request).
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "dd-MM-yyyy"
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.calendar = Calendar(identifier: .gregorian)
        let deviceDateString = dateFormatter.string(from: Date())

        var decoded = try await fetchDecoded(dateString: deviceDateString, city: city, method: method, asrMethod: asrMethod)
        let cityTimeZone = resolvedTimeZone(from: decoded, logFallback: false)
        dateFormatter.timeZone = cityTimeZone.timeZone
        let cityDateString = dateFormatter.string(from: Date())
        if cityDateString != deviceDateString {
            // The city is already (or still) on a different day: re-fetch
            // once with the city's date. No further re-fetch — a second
            // response is accepted as-is even if midnight crossed mid-fetch.
            decoded = try await fetchDecoded(dateString: cityDateString, city: city, method: method, asrMethod: asrMethod)
        }
        return try buildResult(from: decoded)
    }

    private func fetchDecoded(dateString: String, city: PrayerCityPreset, method: PrayerCalculationMethod, asrMethod: AsrJuristicMethod) async throws -> AladhanTimings {
        // Aladhan school: 0 = Shafi, 1 = Hanafi.
        let school = asrMethod == .hanafi ? 1 : 0
        let urlString = "https://api.aladhan.com/v1/timings/\(dateString)?latitude=\(city.latitude)&longitude=\(city.longitude)&method=\(method.aladhanMethod)&school=\(school)"
        guard let url = URL(string: urlString) else { throw QuranApiError.invalidURL(urlString) }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw QuranApiError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? 0, urlString)
        }
        return try JSONDecoder().decode(AladhanTimings.self, from: data)
    }

    /// Resolves the city timezone from `meta.timezone`. M-P2: a missing or
    /// invalid zone falls back to the device zone, but never silently —
    /// the fallback is logged and flagged on the result for the UI.
    private func resolvedTimeZone(from decoded: AladhanTimings, logFallback: Bool = true) -> (timeZone: TimeZone, isFallback: Bool) {
        if let tzID = decoded.data.meta?.timezone, let tz = TimeZone(identifier: tzID) {
            return (tz, false)
        }
        if logFallback {
            print("PrayerService: meta.timezone missing or invalid (\(decoded.data.meta?.timezone ?? "nil")); falling back to device time zone \(TimeZone.current.identifier) — displayed times are device time, NEXT may be wrong for a foreign city")
        }
        return (TimeZone.current, true)
    }

    private func buildResult(from decoded: AladhanTimings) throws -> PrayerTimingsResult {
        // M-P1: `timings` itself is optional in the decode; a wholly
        // missing block is a decoding failure, not an empty list.
        guard let t = decoded.data.timings else {
            throw QuranApiError.decoding("Aladhan response has no timings")
        }
        let (tz, isFallback) = resolvedTimeZone(from: decoded)

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"
        timeFormatter.locale = Locale(identifier: "en_US_POSIX")
        timeFormatter.calendar = Calendar(identifier: .gregorian)
        // C1 (fixed together with M-P5): the timings are wall-clock times
        // in the CITY's timezone, so the parser MUST use the city zone —
        // the old code left the formatter on the device zone while the
        // calendar read components in the city zone, shifting every
        // prayer by the full device<->city offset. Formatter and calendar
        // now both use the same city zone before any parsing happens.
        timeFormatter.timeZone = tz
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        calendar.locale = Locale(identifier: "en_US_POSIX")

        func date(for hhmm: String) -> Date? {
            guard let base = timeFormatter.date(from: String(hhmm.prefix(5))) else { return nil }
            let comps = calendar.dateComponents([.hour, .minute], from: base)
            let hour = comps.hour ?? 0
            let minute = comps.minute ?? 0
            let now = Date()
            if let d = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) {
                return d
            }
            // m-P2: the hour:minute does not exist (spring-forward DST gap).
            // Take the next valid time matching that hour/minute instead of
            // silently dropping the prayer.
            return calendar.nextDate(
                after: calendar.startOfDay(for: now),
                matching: DateComponents(hour: hour, minute: minute, second: 0),
                matchingPolicy: .nextTimePreservingSmallerComponents)
        }

        // M-P1: each timing is optional — build rows only for the ones present.
        let slots: [(PrayerSlot, String?)] = [
            (.fajr, t.Fajr), (.sunrise, t.Sunrise), (.dhuhr, t.Dhuhr),
            (.asr, t.Asr), (.maghrib, t.Maghrib), (.isha, t.Isha)
        ]
        let now = Date()
        var rows: [PrayerTimeRow] = []
        var unparseable: [PrayerSlot] = []
        for (slot, hhmm) in slots {
            guard let hhmm else { continue }
            if let d = date(for: hhmm) {
                rows.append(PrayerTimeRow(slot: slot, time: d, isNext: false))
            } else {
                // M-P4: an unparseable time is logged, not silently dropped
                // without trace. Present slots still render; see below for
                // the total-failure case.
                unparseable.append(slot)
                print("PrayerService: could not parse \(slot.rawValue) time \"\(hhmm)\"; row omitted")
            }
        }
        // M-P4: total failure is an error, not a blank list — the view
        // shows its error state with Retry instead of an empty list.
        guard !rows.isEmpty else {
            throw QuranApiError.decoding("No prayer times could be parsed (unparseable: \(unparseable.map(\.rawValue).joined(separator: ", ")))")
        }

        // Next prayer: first time after now, else tomorrow's Fajr.
        var nextIsTomorrow = false
        if let idx = rows.firstIndex(where: { $0.time > now }) {
            rows[idx] = PrayerTimeRow(slot: rows[idx].slot, time: rows[idx].time, isNext: true)
        } else if let first = rows.first {
            // M-P3: tomorrow's Fajr is tomorrow — add one day to the first
            // row's date instead of marking today's already-past Fajr.
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: first.time) ?? first.time
            rows[0] = PrayerTimeRow(slot: first.slot, time: tomorrow, isNext: true)
            nextIsTomorrow = true
        }
        return PrayerTimingsResult(rows: rows, timeZone: tz, isDeviceTimeFallback: isFallback, nextIsTomorrow: nextIsTomorrow)
    }
}
