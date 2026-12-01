// HomeScreen.swift
// Port of Android HomeScreen.kt: surah list (114), search by name / number / Arabic,
// continue-reading card from last surah/ayah, filter chips (All / Makkan / Madinan).

import SwiftUI

struct HomeScreen: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var searchText = ""
    @State private var filter: RevelationType? = nil
    @State private var selectedSurah: SurahInfo?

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
                continueReadingCard
                filterChips
                List(filteredSurahs) { surah in
                    Button {
                        selectedSurah = surah
                    } label: {
                        SurahRow(surah: surah, language: settings.language)
                    }
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
            }
            .navigationTitle("Al-Quran Korean")
            .searchable(text: $searchText, prompt: settings.language.searchPrompt)
            .navigationDestination(item: $selectedSurah) { surah in
                ReaderScreen(surah: surah)
            }
        }
    }

    private var continueReadingCard: some View {
        Group {
            if let surah = SurahCatalog.surah(number: settings.lastSurahNumber) {
                Button {
                    selectedSurah = surah
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(settings.language.continueReading)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(surah.localizedTitle(language: settings.language)) · \(surah.number):\(settings.lastAyahNumber)")
                                .font(.subheadline.weight(.semibold))
                            Text(surah.localizedSubtitle(language: settings.language))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "play.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color.emerald)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.emerald.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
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
        .padding(.vertical, 8)
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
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
                .font(.system(size: 20))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .padding(.vertical, 2)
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
                        Text("No bookmarks yet")
                            .font(.headline)
                        Text("Tap the bookmark icon beside a verse to save it here.")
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
                                    .font(.system(size: 20))
                                    .environment(\.layoutDirection, .rightToLeft)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Bookmarks")
            .navigationDestination(item: Binding(
                get: { selected.map { SurahCatalog.surah(number: $0.surah) } ?? nil },
                set: { _ in selected = nil }
            )) { surah in
                ReaderScreen(surah: surah, startAyah: selected?.ayah ?? 1)
            }
        }
    }
}
