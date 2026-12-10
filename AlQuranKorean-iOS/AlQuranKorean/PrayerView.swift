// PrayerView.swift
// Port of Android PrayerQiblaScreen.kt: city presets, Aladhan prayer times,
// next-prayer highlight, Qibla bearing (great-circle, same formula as Android).
// Note: iOS compass (CLLocationManager heading) is not wired in this first build;
// the bearing is shown as a number + compass dial, and the README lists the
// CoreLocation heading step as a follow-up.

import SwiftUI

struct PrayerView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var rows: [PrayerTimeRow] = []
    @State private var isLoading = false
    @State private var loadError: String?
    // M-P5 / C1: the city timezone travels with the rows from PrayerService
    // and is the zone every displayed time is formatted in. It is NOT the
    // device zone: a correct 05:30 Seoul instant must display as 05:30,
    // not as ~15:30 the previous day in Edmonton.
    @State private var cityTimeZone: TimeZone = .current
    @State private var isDeviceTimeFallback = false
    @State private var nextIsTomorrow = false

    private var city: PrayerCityPreset {
        PrayerCityPresets.findById(settings.selectedPrayerCityId)
    }

    private var qibla: Double {
        PrayerService.qiblaBearing(latitude: city.latitude, longitude: city.longitude)
    }

    private var isAtKaaba: Bool {
        PrayerService.isAtKaaba(latitude: city.latitude, longitude: city.longitude)
    }

    private var nextRow: PrayerTimeRow? {
        rows.first { $0.isNext }
    }

    // m-P5: a single task keyed on city + method + asr method. SwiftUI
    // cancels the in-flight load when the key changes, so a slow fetch
    // for the old city can no longer overwrite the new city's rows.
    private var loadKey: String {
        "\(city.id)-\(settings.prayerMethod.rawValue)-\(settings.asrMethod.rawValue)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    cityPicker
                    qiblaCard
                    if isLoading {
                        ProgressView("Loading prayer times…")
                    } else if let loadError {
                        Text(loadError)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        Button(settings.language.retryLabel) { Task { await load() } }
                            .buttonStyle(.borderedProminent)
                    } else if rows.isEmpty {
                        // M-P4: an empty result is an explicit state, never
                        // a blank list under a normal-looking Qibla card.
                        Text(timesUnavailableLabel)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        Button(settings.language.retryLabel) { Task { await load() } }
                            .buttonStyle(.borderedProminent)
                    } else {
                        if isDeviceTimeFallback {
                            // M-P2: surfaced, never silent.
                            Text(deviceTimeLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }
                        prayerList
                    }
                }
                .padding()
            }
            .navigationTitle(settings.language.prayerQiblaTitle)
            .task(id: loadKey) { await load() }
        }
    }

    private var cityPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(settings.language.cityLabel).font(.headline)
            Picker(settings.language.cityLabel, selection: $settings.selectedPrayerCityId) {
                ForEach(PrayerCityPresets.defaultCities) { preset in
                    Text(preset.localizedName(language: settings.language)).tag(preset.id)
                }
            }
            .pickerStyle(.menu)
            Text("\(city.latitude, specifier: "%.4f"), \(city.longitude, specifier: "%.4f")")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker(settings.language.calculationMethodLabel, selection: $settings.prayerMethod) {
                ForEach(PrayerCalculationMethod.allCases) { method in
                    Text(method.localizedTitle(language: settings.language)).tag(method)
                }
            }
            .pickerStyle(.menu)
            Picker(settings.language.asrMethodLabel, selection: $settings.asrMethod) {
                ForEach(AsrJuristicMethod.allCases) { method in
                    Text(method.title).tag(method)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var qiblaCard: some View {
        VStack(spacing: 8) {
            Text(settings.language.qiblaDirectionLabel)
                .font(.headline)
            if isAtKaaba {
                // m-P3: at the Kaaba a bearing is undefined — say so
                // instead of showing an arbitrary "0° N".
                Text(atKaabaLabel)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
            } else {
                ZStack {
                    Circle()
                        .stroke(Color.emerald.opacity(0.4), lineWidth: 2)
                        .frame(width: 140, height: 140)
                    Image(systemName: "arrow.up")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.emerald)
                        .rotationEffect(.degrees(qibla))
                    Text("N")
                        .font(.caption.weight(.bold))
                        .offset(y: -62)
                }
                Text("\(Int(qibla))° \(PrayerService.cardinalDirection(degrees: qibla)) · \(settings.language.fromTrueNorth)")
                    .font(.subheadline)
            }
            if let next = nextRow {
                Text("\(settings.language.nextPrayerPrefix): \(next.slot.localizedTitle(language: settings.language)) · \(formatted(next.time))\(nextIsTomorrow ? " · \(tomorrowLabel)" : "")")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.emerald)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color.emerald.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
    }

    private var prayerList: some View {
        VStack(spacing: 6) {
            ForEach(rows) { row in
                HStack {
                    Text(row.slot.localizedTitle(language: settings.language))
                        .font(.headline)
                    Spacer()
                    Text(formatted(row.time))
                        .font(.headline)
                        .monospacedDigit()
                    if row.isNext {
                        Text(settings.language.nextLabel)
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.emerald, in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                .padding()
                .background(
                    row.isNext ? Color.emerald.opacity(0.18) : Color.secondary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 12)
                )
            }
        }
    }

    // m-P7: one shared formatter, not a new one per row per render.
    // Its timeZone is set to the city zone on every call (M-P5) — the
    // zone arrives with the rows from PrayerService.
    private static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        return f
    }()

    private func formatted(_ date: Date) -> String {
        Self.displayFormatter.timeZone = cityTimeZone
        return Self.displayFormatter.string(from: date)
    }

    private func load() async {
        isLoading = true
        loadError = nil
        do {
            let result = try await PrayerService.shared.fetchTodayTimings(
                city: city, method: settings.prayerMethod, asrMethod: settings.asrMethod)
            // m-P5: a load cancelled by a newer city/method change must
            // not overwrite the newer rows.
            guard !Task.isCancelled else { return }
            rows = result.rows
            cityTimeZone = result.timeZone
            isDeviceTimeFallback = result.isDeviceTimeFallback
            nextIsTomorrow = result.nextIsTomorrow
        } catch {
            guard !Task.isCancelled else { return }
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    /// Drafted inline in all six languages, like the other
    /// SettingsScreen labels (build 11, C7 pattern).
    private var timesUnavailableLabel: String {
        switch settings.language {
        case .korean: return "기도 시간을 불러올 수 없습니다."
        case .urdu: return "نماز کے اوقات دستیاب نہیں ہیں۔"
        case .english: return "Prayer times unavailable."
        case .hindi: return "नमाज़ के समय उपलब्ध नहीं हैं।"
        case .spanish: return "Horarios de oración no disponibles."
        case .bengali: return "নামাজের সময় পাওয়া যাচ্ছে না।"
        }
    }

    private var deviceTimeLabel: String {
        switch settings.language {
        case .korean: return "도시 시간대를 알 수 없어 기기 시간으로 표시됩니다."
        case .urdu: return "شہر کا ٹائم زون معلوم نہیں — اوقات ڈیوائس کے وقت میں دکھائے جا رہے ہیں۔"
        case .english: return "City time zone unknown — times shown in device time."
        case .hindi: return "शहर का समय क्षेत्र ज्ञात नहीं — समय डिवाइस समय में दिखाया जा रहा है।"
        case .spanish: return "Zona horaria de la ciudad desconocida — horas en hora del dispositivo."
        case .bengali: return "শহরের সময় অঞ্চল অজানা — সময় ডিভাইসের সময়ে দেখানো হচ্ছে।"
        }
    }

    private var tomorrowLabel: String {
        switch settings.language {
        case .korean: return "내일"
        case .urdu: return "کل"
        case .english: return "tomorrow"
        case .hindi: return "कल"
        case .spanish: return "mañana"
        case .bengali: return "আগামীকাল"
        }
    }

    private var atKaabaLabel: String {
        switch settings.language {
        case .korean: return "카바에 계십니다 — 방향이 없습니다."
        case .urdu: return "آپ کعبہ میں ہیں — کوئی سمت نہیں۔"
        case .english: return "You are at the Kaaba."
        case .hindi: return "आप काबा में हैं।"
        case .spanish: return "Estás en la Kaaba."
        case .bengali: return "আপনি কাবায় আছেন।"
        }
    }
}
