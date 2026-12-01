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

    private var city: PrayerCityPreset {
        PrayerCityPresets.findById(settings.selectedPrayerCityId)
    }

    private var qibla: Double {
        PrayerService.qiblaBearing(latitude: city.latitude, longitude: city.longitude)
    }

    private var nextRow: PrayerTimeRow? {
        rows.first { $0.isNext }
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
                    } else {
                        prayerList
                    }
                }
                .padding()
            }
            .navigationTitle(settings.language.prayerQiblaTitle)
            .task { await load() }
            .onChange(of: settings.selectedPrayerCityId) { _, _ in Task { await load() } }
            .onChange(of: settings.prayerMethod) { _, _ in Task { await load() } }
            .onChange(of: settings.asrMethod) { _, _ in Task { await load() } }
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
                    Text(method.title).tag(method)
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
            if let next = nextRow {
                Text("\(settings.language.nextPrayerPrefix): \(next.slot.title) · \(formatted(next.time))")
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
                    Text(row.slot.title)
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

    private func formatted(_ date: Date) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        return f.string(from: date)
    }

    private func load() async {
        isLoading = true
        loadError = nil
        do {
            rows = try await PrayerService.shared.fetchTodayTimings(
                city: city, method: settings.prayerMethod, asrMethod: settings.asrMethod)
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }
}
