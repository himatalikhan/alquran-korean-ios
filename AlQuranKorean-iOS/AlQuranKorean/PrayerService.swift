// PrayerService.swift
// Port of Android PrayerQiblaCalculator (batoulapps Adhan library -> Aladhan API,
// because iOS has no bundled Adhan library and the task specifies Aladhan).
// Qibla bearing uses the same great-circle formula as Android.

import Foundation

struct AladhanTimings: Decodable {
    struct Data: Decodable {
        struct Timings: Decodable {
            let Fajr: String
            let Sunrise: String
            let Dhuhr: String
            let Asr: String
            let Maghrib: String
            let Isha: String
        }
        struct Meta: Decodable {
            let timezone: String?
        }
        let timings: Timings
        let meta: Meta?
    }
    let data: Data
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

    static func cardinalDirection(degrees: Double) -> String {
        let dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let idx = Int((degrees / 45).rounded()) % 8
        return dirs[idx]
    }

    /// Aladhan timings for today: method 3 (Muslim World League) is the Android default.
    func fetchTodayTimings(city: PrayerCityPreset, method: PrayerCalculationMethod, asrMethod: AsrJuristicMethod) async throws -> [PrayerTimeRow] {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd-MM-yyyy"
        let dateString = formatter.string(from: Date())
        // Aladhan school: 0 = Shafi, 1 = Hanafi.
        let school = asrMethod == .hanafi ? 1 : 0
        let urlString = "https://api.aladhan.com/v1/timings/\(dateString)?latitude=\(city.latitude)&longitude=\(city.longitude)&method=\(method.aladhanMethod)&school=\(school)"
        guard let url = URL(string: urlString) else { throw QuranApiError.invalidURL(urlString) }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw QuranApiError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? 0, urlString)
        }
        let decoded = try JSONDecoder().decode(AladhanTimings.self, from: data)
        let t = decoded.data.timings
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"
        // The timings are wall-clock times in the CITY's timezone, not
        // the device's: build the dates in the city's zone (from
        // meta.timezone) so the NEXT highlight compares like with like.
        var calendar = Calendar.current
        if let tzID = decoded.data.meta?.timezone, let tz = TimeZone(identifier: tzID) {
            calendar.timeZone = tz
        }
        func date(for hhmm: String) -> Date? {
            guard let base = timeFormatter.date(from: String(hhmm.prefix(5))) else { return nil }
            let comps = calendar.dateComponents([.hour, .minute], from: base)
            return calendar.date(bySettingHour: comps.hour ?? 0, minute: comps.minute ?? 0, second: 0, of: Date())
        }
        let slots: [(PrayerSlot, String)] = [
            (.fajr, t.Fajr), (.sunrise, t.Sunrise), (.dhuhr, t.Dhuhr),
            (.asr, t.Asr), (.maghrib, t.Maghrib), (.isha, t.Isha)
        ]
        let now = Date()
        var rows: [PrayerTimeRow] = []
        for (slot, hhmm) in slots {
            if let d = date(for: hhmm) {
                rows.append(PrayerTimeRow(slot: slot, time: d, isNext: false))
            }
        }
        // Next prayer: first time after now, else tomorrow's Fajr.
        if let idx = rows.firstIndex(where: { $0.time > now }) {
            rows[idx] = PrayerTimeRow(slot: rows[idx].slot, time: rows[idx].time, isNext: true)
        } else if let first = rows.first {
            rows[0] = PrayerTimeRow(slot: first.slot, time: first.time, isNext: true)
        }
        return rows
    }
}
