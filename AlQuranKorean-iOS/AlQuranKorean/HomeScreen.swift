// HomeScreen.swift
// Port of Android HomeScreen.kt: surah list (114), search by name / number / Arabic,
// continue-reading card from last surah/ayah, filter chips (All / Makkan / Madinan).

import SwiftUI

struct HomeScreen: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var searchText = ""
    @State private var filter: RevelationType? = nil
    @State private var selectedSurah: SurahInfo?
    /// Build 5 — Juzz jump: the picker sheet, and the ayah the reader
    /// should land on (1 for a plain surah tap, the juz start otherwise).
    @State private var showJuzzPicker = false
    @State private var jumpAyah = 1

    private var filteredSurahs: [SurahInfo] {
        var list = SurahCatalog.allSurahs
        if let filter { list = list.filter { $0.revelationType == filter } }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return list }
        let lower = query.lowercased()
        return list.filter { surah in
            surah.koreanName.lowercased().contains(lower)
            || surah.transliteratedName.lowercased().contains(lower)
            || surah.arabicName.contains(query)
            || surah.koreanMeaning.lowercased().contains(lower)
            || String(surah.number) == query
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                languageHeader
                continueReadingCard
                filterChips
                juzzJumpButton
                List(filteredSurahs) { surah in
                    Button {
                        jumpAyah = 1
                        selectedSurah = surah
                    } label: {
                        SurahRow(surah: surah, language: settings.language)
                    }
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
            }
            .navigationTitle("Al-Quran Korean")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: settings.language.searchPrompt)
            .navigationDestination(item: $selectedSurah) { surah in
                ReaderScreen(surah: surah, startAyah: jumpAyah)
            }
            .sheet(isPresented: $showJuzzPicker) {
                JuzzPickerSheet(
                    title: juzzPickerTitle,
                    name: { juz in juzzDisplayName(juz) },
                    onSelect: { juz in
                        if let start = SurahCatalog.juzStart(juz: juz) {
                            jumpAyah = start.ayah
                            selectedSurah = SurahCatalog.surah(number: start.surah)
                        }
                        showJuzzPicker = false
                    }
                )
            }
            .onAppear { openSiriRequestedSurahIfAny() }
        }
    }

    /// Interface-language switcher (build 3): the title row from the
    /// reference image — القرآن الكريم / 성 꾸란 — with the three
    /// language pills below it. Tapping a pill sets settings.language,
    /// which drives the WHOLE interface: every label, menu and button
    /// in every screen re-renders in that language at once (all UI
    /// strings come from settings.language), and the choice is saved
    /// by AppSettings.language's didSet. The Settings picker binds to
    /// the same value, so the two stay in sync.
    private var languageHeader: some View {
        VStack(spacing: 6) {
            HStack {
                Text("성 꾸란")
                    .font(.system(size: 22, weight: .bold))
                Spacer()
                Text("القرآن الكريم")
                    .font(.custom("Amiri", size: 22))
            }
            // Build 5 fix 5: the six pills in one HStack overflowed the
            // screen and wrapped mid-word ("Es-pañ-ol"). A horizontal
            // scroll row keeps every pill whole; the user swipes to
            // reach the last languages.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            settings.language = lang
                        } label: {
                            Text(lang.nativeLabel)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(settings.language == lang ? Color.orange : Color.secondary.opacity(0.15), in: Capsule())
                                .foregroundStyle(settings.language == lang ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(lang.nativeLabel)
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private var continueReadingCard: some View {
        Group {
            if let surah = SurahCatalog.surah(number: settings.lastSurahNumber) {
                Button {
                    jumpAyah = settings.lastAyahNumber
                    selectedSurah = surah
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.circle.fill")
                            .font(.body)
                            .foregroundStyle(Color.emerald)
                        Text("\(settings.language.continueReading): \(surah.localizedTitle(language: settings.language)) \(surah.number):\(settings.lastAyahNumber)")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.emerald.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal)
                    .padding(.top, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var filterChips: some View {
        HStack(spacing: 8) {
            FilterChip(title: settings.language.allSurahsLabel, isSelected: filter == nil) { filter = nil }
            FilterChip(title: settings.language.makkanLabel, isSelected: filter == .makkah) { filter = .makkah }
            FilterChip(title: settings.language.madinanLabel, isSelected: filter == .madinah) { filter = .madinah }
            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
    }

    /// Build 5 — "Jump to Juzz" (Table D, D9): opens the Juzz picker sheet.
    private var juzzJumpButton: some View {
        Button {
            showJuzzPicker = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "list.number")
                    .font(.body)
                    .foregroundStyle(Color.emerald)
                Text(jumpToJuzzLabel)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.emerald.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal)
            .padding(.top, 4)
        }
        .buttonStyle(.plain)
    }

    /// Build 5 — Juzz labels (Table D, D9/D10/D11). EN/HI/ES/BN are the
    /// approved wording; KO/UR follow the app's own existing words for
    /// juz (반 주즈 / نصف پارہ) — they were never drafted in the table.
    private var jumpToJuzzLabel: String {
        switch settings.language {
        case .korean: return "주즈로 이동"
        case .urdu: return "پارے پر جائیں"
        case .english: return "Jump to Juzz"
        case .hindi: return "पारे पर जाएँ"
        case .spanish: return "Ir al Juzz"
        case .bengali: return "জুজে যান"
        }
    }

    private var juzzPickerTitle: String {
        switch settings.language {
        case .korean: return "주즈"
        case .urdu: return "پارہ"
        case .english: return "Juzz"
        case .hindi: return "पारा"
        case .spanish: return "Juzz"
        case .bengali: return "জুজ"
        }
    }

    private func juzzDisplayName(_ juz: Int) -> String {
        switch settings.language {
        case .korean: return "주즈 \(juz)"
        case .urdu: return "پارہ \(juz)"
        case .english: return "Juzz \(juz)"
        case .hindi: return "पारा \(juz)"
        case .spanish: return "Juzz \(juz)"
        case .bengali: return "জুজ \(juz)"
        }
    }

    /// Build 5 — Siri shortcut: the PlaySurahIntent stores the requested
    /// surah in UserDefaults and opens the app; HomeScreen consumes it
    /// once (key removed after use) and opens that surah.
    private func openSiriRequestedSurahIfAny() {
        guard let number = UserDefaults.standard.object(forKey: "siri_requested_surah") as? Int else { return }
        UserDefaults.standard.removeObject(forKey: "siri_requested_surah")
        guard (1...114).contains(number), let surah = SurahCatalog.surah(number: number) else { return }
        jumpAyah = 1
        selectedSurah = surah
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? Color.emerald : Color.secondary.opacity(0.15), in: Capsule())
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

struct SurahRow: View {
    let surah: SurahInfo
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Image(systemName: "seal.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.emerald.opacity(0.25))
                Text("\(surah.number)")
                    .font(.caption.weight(.bold))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(surah.localizedTitle(language: language))
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(surah.localizedSubtitle(language: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            Text(surah.arabicName)
                .font(.custom("Amiri", size: 20))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .padding(.vertical, 2)
    }
}

/// Build 5 — Juzz picker sheet: Juzz 1–30, each row showing where that
/// Juzz starts (surah title + surah:ayah). The start comes from
/// SurahCatalog.juzStart (SurahCatalog.swift).
struct JuzzPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    let title: String
    let name: (Int) -> String
    let onSelect: (Int) -> Void

    var body: some View {
        NavigationStack {
            List(1...30, id: \.self) { juz in
                Button {
                    onSelect(juz)
                } label: {
                    HStack {
                        Text(name(juz))
                            .font(.headline)
                        Spacer()
                        if let start = SurahCatalog.juzStart(juz: juz),
                           let surah = SurahCatalog.surah(number: start.surah) {
                            Text("\(surah.localizedTitle(language: settings.language)) \(start.surah):\(start.ayah)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
        }
    }
}

// MARK: - Bookmarks

struct BookmarksScreen: View {
    @EnvironmentObject private var bookmarks: BookmarkStore
    @EnvironmentObject private var settings: AppSettings
    @State private var selected: (surah: Int, ayah: Int)?

    var body: some View {
        NavigationStack {
            Group {
                if bookmarks.bookmarks.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "bookmark")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(settings.language.noBookmarksLabel)
                            .font(.headline)
                        Text(settings.language.bookmarksHint)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }
                } else {
                    List(bookmarks.bookmarks) { mark in
                        Button {
                            selected = (mark.surahNumber, mark.ayahNumber)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(mark.surahNumber):\(mark.ayahNumber)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.emerald)
                                Text(mark.arabicText)
                                    .font(.custom("Amiri", size: 20))
                                    .environment(\.layoutDirection, .rightToLeft)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            .navigationTitle(settings.language.bookmarksTitle)
            .navigationDestination(item: Binding(
                get: { selected.map { SurahCatalog.surah(number: $0.surah) } ?? nil },
                set: { _ in selected = nil }
            )) { surah in
                ReaderScreen(surah: surah, startAyah: selected?.ayah ?? 1)
            }
        }
    }
}
