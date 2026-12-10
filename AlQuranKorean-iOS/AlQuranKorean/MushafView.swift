// MushafView.swift
// Port of Android Mushaf15LinePageView.kt: the surah as continuous Arabic
// text (ayahs joined, with ﴿n﴾ markers), paginated into 15-line pages
// like a printed mushaf, swiped left/right. Pagination uses CoreText so
// the line breaks are real measured line breaks, not a character guess.

import SwiftUI
import CoreText

struct MushafView: View {
    let surah: SurahInfo
    let ayahs: [AyahItem]
    /// Build 11 cold-audit fix (M-R2): the ayah "Continue reading" /
    /// Siri asked for — the view opens on the page containing it
    /// instead of page 1. ReaderScreen passes the clamped start ayah.
    let startAyah: Int
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var audio: AudioService
    @Binding var isFullScreen: Bool
    let onPlayFromAyah: (Int) -> Void

    @State private var pages: [MushafPage] = []
    @State private var currentPage = 0
    @State private var pageSize: CGSize = .zero
    @State private var effectiveFontSize: CGFloat = 26
    /// When the user turns a page by hand, auto-scroll leaves the page
    /// alone for a few seconds instead of snapping it back to the ayah
    /// that is playing. `autoScrolling` marks page changes the app made
    /// itself, so they are not mistaken for a manual swipe.
    @State private var lastManualPageChange = Date.distantPast
    @State private var autoScrolling = false

    struct MushafPage: Identifiable {
        let id: Int
        let range: NSRange
        let ayahNumbers: [Int]
    }

    /// The whole surah as one continuous Arabic string, with ayah markers.
    /// Build 11 (C6) — markers follow the same Eastern-Arabic rule as
    /// the ReaderScreen medallion: Eastern Arabic numerals (١٢٣) in the
    /// Urdu interface, Western (123) elsewhere.
    private var continuousText: NSAttributedString {
        let result = NSMutableAttributedString()
        for ayah in ayahs {
            if result.length > 0 { result.append(NSAttributedString(string: " ")) }
            result.append(NSAttributedString(string: ayah.arabicUthmani))
            result.append(NSAttributedString(string: ayahMarker(ayah.ayahNumber)))
        }
        return result
    }

    /// One ayah marker, e.g. " ﴿٢﴾" in Urdu, " ﴿2﴾" elsewhere.
    private func ayahMarker(_ number: Int) -> String {
        " ﴿\(markerDigits(number))﴾"
    }

    /// Western digits → Eastern Arabic numerals (١٢٣), Urdu only —
    /// same rule as the ReaderScreen medallion.
    private func markerDigits(_ number: Int) -> String {
        easternDigits(String(number))
    }

    /// Convert any Western digits in `text` to Eastern Arabic numerals,
    /// Urdu only. Shared by the ayah markers and the footer labels
    /// (M-U1): the labels are built in Models.swift, which this file
    /// must not edit, so the conversion is applied to the finished
    /// label string here instead.
    private func easternDigits(_ text: String) -> String {
        guard settings.language == .urdu else { return text }
        let digits = ["٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩"]
        return text.map { ch -> String in
            guard let value = ch.wholeNumberValue else { return String(ch) }
            return digits[value]
        }.joined()
    }

    /// Char offset where each ayah starts in the continuous string.
    /// Must be UTF-16 counts: NSAttributedString / CoreText ranges are
    /// UTF-16, while String.count counts grapheme clusters — Arabic with
    /// diacritics made the offsets drift, so pages got the wrong ayahs
    /// and auto-scroll could not find the playing ayah.
    private var ayahStartOffsets: [Int: Int] {
        var map: [Int: Int] = [:]
        var offset = 0
        for ayah in ayahs {
            if offset > 0 { offset += 1 } // the joining space
            map[ayah.ayahNumber] = offset
            offset += ayah.arabicUthmani.utf16.count + ayahMarker(ayah.ayahNumber).utf16.count
        }
        return map
    }

    /// Char offset where each ayah ends in the continuous string
    /// (UTF-16, like ayahStartOffsets). An ayah's end is its start
    /// plus its Arabic text and marker; the joining space belongs to
    /// the gap before the next ayah.
    private var ayahEndOffsets: [Int: Int] {
        var map: [Int: Int] = [:]
        var offset = 0
        for ayah in ayahs {
            if offset > 0 { offset += 1 } // the joining space
            offset += ayah.arabicUthmani.utf16.count + ayahMarker(ayah.ayahNumber).utf16.count
            map[ayah.ayahNumber] = offset
        }
        return map
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            TabView(selection: $currentPage) {
                ForEach(pages) { page in
                    pageView(page, size: size)
                        .tag(page.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .onAppear { repaginate(size: size); jumpToStartAyah() }
            .onChange(of: size) { _, newSize in repaginate(size: newSize) }
            .onChange(of: ayahs.count) { _, _ in repaginate(size: size) }
            .onChange(of: surah.number) { _, _ in repaginate(size: size); jumpToStartAyah() }
            .onChange(of: settings.arabicFontSize) { _, _ in repaginate(size: size) }
            .onChange(of: currentPage) { _, _ in
                // A page change the app made itself is not a manual swipe.
                if autoScrolling { autoScrolling = false; return }
                lastManualPageChange = Date()
            }
            .onChange(of: audio.currentAyah) { _, newValue in
                guard settings.autoScrollOnAudioSync, let ayah = newValue else { return }
                guard let idx = pages.firstIndex(where: { $0.ayahNumbers.contains(ayah) }), idx != currentPage else { return }
                // Never pull the page backwards while the user is reading
                // ahead, and leave it alone for 10 seconds after a manual
                // swipe — otherwise the page snaps back under his finger.
                guard idx > currentPage else { return }
                guard Date().timeIntervalSince(lastManualPageChange) > 10 else { return }
                autoScrolling = true
                withAnimation { currentPage = idx }
            }
        }
    }

    private func pageView(_ page: MushafPage, size: CGSize) -> some View {
        let isFirstPage = page.id == 0
        let showBismillah = surah.number != 1 && surah.number != 9
        return VStack(spacing: 8) {
            if isFirstPage {
                Text(surah.arabicName)
                    .font(.custom("Amiri", size: 28))
                    .environment(\.layoutDirection, .rightToLeft)
                if showBismillah {
                    Text("بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ")
                        .font(.custom("Amiri", size: 22))
                        .environment(\.layoutDirection, .rightToLeft)
                }
            }
            Text(pageAttributedText(page))
                // Build 11 (B19) — mushaf page in the theme text colour.
                .foregroundStyle(settings.themeMode.textColor)
                .environment(\.layoutDirection, .rightToLeft)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                // Build 8 — a tap never toggles fullscreen: the floating
                // ••• button is the only way in and out. It only brings
                // the player bar back when the bar was hidden by the
                // Settings toggle, and only outside fullscreen.
                .onTapGesture { if !isFullScreen && settings.hidePlayerBar { settings.hidePlayerBar = false } }
            // Build 8 — hidden in fullscreen: reading shows only the
            // mushaf pages (swipe still turns pages); the floating •••
            // button is the only way back to the controls.
            if !isFullScreen {
                HStack {
                    Button {
                        if currentPage > 0 {
                            withAnimation { currentPage -= 1 }
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.title3.weight(.semibold))
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .disabled(currentPage <= 0)
                    Button {
                        if let first = page.ayahNumbers.first { onPlayFromAyah(first) }
                    } label: {
                        Label(settings.language.playThisPageLabel, systemImage: "play.fill")
                            .font(.caption.weight(.semibold))
                    }
                    Spacer()
                    if let playing = audio.currentAyah, page.ayahNumbers.contains(playing) {
                        Text(easternDigits(settings.language.playingAyahLabel(playing)))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.emerald)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Text(easternDigits(settings.language.pageOfLabel(page.id + 1, total: pages.count)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Button {
                        if currentPage < pages.count - 1 {
                            withAnimation { currentPage += 1 }
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.title3.weight(.semibold))
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .disabled(currentPage >= pages.count - 1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func pageAttributedText(_ page: MushafPage) -> AttributedString {
        // Defensive clamp (M-U3): a stale page range from a previous
        // surah must never slice past the end of the current text —
        // attributedSubstring throws on an out-of-bounds NSRange.
        let text = continuousText
        let location = min(page.range.location, text.length)
        let length = min(page.range.length, max(0, text.length - location))
        let sub = text.attributedSubstring(from: NSRange(location: location, length: length))
        let mutable = NSMutableAttributedString(attributedString: sub)
        let paragraph = NSMutableParagraphStyle()
        paragraph.baseWritingDirection = .rightToLeft
        paragraph.alignment = .justified
        paragraph.lineSpacing = 8
        mutable.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: mutable.length))
        // Build 6 — Amiri (bundled); fall back to the system font if it
        // ever fails to load, so the page never blanks.
        mutable.addAttribute(.font, value: UIFont(name: "Amiri", size: effectiveFontSize) ?? UIFont.systemFont(ofSize: effectiveFontSize), range: NSRange(location: 0, length: mutable.length))
        return AttributedString(mutable)
    }

    private func repaginate(size: CGSize) {
        guard size.width > 100, size.height > 200, !ayahs.isEmpty else { return }
        pageSize = size
        let fontSize = CGFloat(settings.arabicFontSize)
        // 15 lines must fit on screen; shrink the font (down to 68%) if needed.
        let availableHeight = size.height - 140
        let rawLineHeight = fontSize * 1.82
        let lineHeight = min(rawLineHeight, availableHeight / 15)
        let scale = max(0.68, lineHeight / rawLineHeight)
        // Build 6 — measure with Amiri, the same font the page renders
        // with (pageAttributedText): a different measuring font would
        // split the pages at the wrong places.
        let effectiveFont = UIFont(name: "Amiri", size: fontSize * scale) ?? UIFont.systemFont(ofSize: fontSize * scale)
        effectiveFontSize = fontSize * scale
        let text = continuousText
        let mutable = NSMutableAttributedString(attributedString: text)
        let paragraph = NSMutableParagraphStyle()
        paragraph.baseWritingDirection = .rightToLeft
        paragraph.alignment = .justified
        mutable.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: mutable.length))
        mutable.addAttribute(.font, value: effectiveFont, range: NSRange(location: 0, length: mutable.length))
        let framesetter = CTFramesetterCreateWithAttributedString(mutable)
        let pageWidth = size.width - 32
        let pageHeight = 15 * lineHeight
        var ranges: [NSRange] = []
        var offset = 0
        while offset < mutable.length {
            let path = CGPath(rect: CGRect(origin: .zero, size: CGSize(width: pageWidth, height: pageHeight)), transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: offset, length: 0), path, nil)
            let visible = CTFrameGetVisibleStringRange(frame)
            guard visible.length > 0 else {
                // A frame that yields no visible characters must not
                // silently drop the rest of the surah — keep the
                // remainder as one final page instead.
                ranges.append(NSRange(location: offset, length: mutable.length - offset))
                break
            }
            ranges.append(NSRange(location: visible.location, length: visible.length))
            offset = visible.location + visible.length
        }
        if ranges.isEmpty {
            ranges = [NSRange(location: 0, length: mutable.length)]
        }
        let starts = ayahStartOffsets
        let ends = ayahEndOffsets
        pages = ranges.enumerated().map { idx, range in
            // M-U2 — attribute an ayah to every page its text overlaps,
            // not just the page where it starts: a long ayah spanning
            // pages must be playable and auto-scrollable from every
            // page it appears on.
            let pageStart = range.location
            let pageEnd = range.location + range.length
            let ayahsOnPage = ayahs.filter { ayah in
                let start = starts[ayah.ayahNumber] ?? 0
                let end = ends[ayah.ayahNumber] ?? start
                return start < pageEnd && end > pageStart
            }.map(\.ayahNumber)
            return MushafPage(id: idx, range: range, ayahNumbers: ayahsOnPage)
        }
        currentPage = min(currentPage, max(0, pages.count - 1))
    }

    /// Build 11 cold-audit fix (M-R2): open on the page containing
    /// startAyah (M-U2 overlap attribution guarantees every ayah is
    /// on at least one page). Marked as an app-made change, not a
    /// manual swipe. A no-op when startAyah is 1 or the pages are
    /// not built yet.
    private func jumpToStartAyah() {
        guard startAyah > 1, !pages.isEmpty else { return }
        guard let idx = pages.firstIndex(where: { $0.ayahNumbers.contains(startAyah) }) else { return }
        autoScrolling = true
        currentPage = idx
    }
}
