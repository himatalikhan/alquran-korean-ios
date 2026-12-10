// AyahShareCard.swift
// Share one ayah as an image: the Arabic text + the translation in the
// interface language + the surah/ayah reference, on a deep-emerald card.
// Rendered off-screen with ImageRenderer (iOS 16+) and handed to the
// system share sheet (WhatsApp, Instagram, save to Photos, ...).
// The card is also free promotion: every shared image carries the app name.

import SwiftUI
import UIKit

struct AyahShareCardView: View {
    let ayah: AyahItem
    let surah: SurahInfo
    let language: AppLanguage
    let arabicFontSize: Double
    let translationFontSize: Double

    var body: some View {
        VStack(alignment: cardAlignment, spacing: 16) {
            Text("\(surah.localizedTitle(language: language))  ·  \(referenceDigits(surah.number)):\(referenceDigits(ayah.ayahNumber))")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(red: 0.80, green: 0.65, blue: 0.25))
                .multilineTextAlignment(cardTextAlignment)
                .frame(maxWidth: .infinity, alignment: cardFrameAlignment)
            Text(ayah.arabicUthmani)
                // m-U5 — explicit Amiri fallback, mirroring MushafView:
                // if the bundled font ever fails to load, the card still
                // renders in the system font instead of blanking.
                .font(Font(UIFont(name: "Amiri", size: arabicFontSize) ?? UIFont.systemFont(ofSize: arabicFontSize)))
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
            let translation = ayah.translation(for: language)
            if !translation.isEmpty {
                Text(translation)
                    .font(.system(size: translationFontSize))
                    .multilineTextAlignment(translationAlignment)
                    .frame(maxWidth: .infinity, alignment: translationFrameAlignment)
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            Text("Al Quran")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.6))
                .multilineTextAlignment(cardTextAlignment)
                .frame(maxWidth: .infinity, alignment: cardFrameAlignment)
        }
        .padding(28)
        .frame(width: 360)
        .background(Color(red: 0.05, green: 0.28, blue: 0.22))
        .foregroundStyle(.white)
    }

    /// Header/footer alignment follows the interface direction
    /// (m-U3): leading for LTR languages, trailing for Urdu — the
    /// Arabic text itself always stays trailing.
    private var cardAlignment: HorizontalAlignment {
        language == .urdu ? .trailing : .leading
    }

    private var cardTextAlignment: TextAlignment {
        language == .urdu ? .trailing : .leading
    }

    private var cardFrameAlignment: Alignment {
        language == .urdu ? .trailing : .leading
    }

    /// Surah:ayah reference digits: Eastern Arabic in Urdu, Western
    /// elsewhere — the same rule as the MushafView ayah markers (m-U3).
    private func referenceDigits(_ number: Int) -> String {
        guard language == .urdu else { return String(number) }
        let digits = ["٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩"]
        return String(number).map { digits[$0.wholeNumberValue ?? 0] }.joined()
    }

    private var translationAlignment: TextAlignment {
        language == .urdu ? .trailing : .leading
    }

    private var translationFrameAlignment: Alignment {
        language == .urdu ? .trailing : .leading
    }
}

/// Render the share card to a 1080px-wide image (360pt at 3x scale).
@MainActor
func renderAyahShareImage(
    ayah: AyahItem,
    surah: SurahInfo,
    language: AppLanguage,
    arabicFontSize: Double,
    translationFontSize: Double
) -> UIImage? {
    let view = AyahShareCardView(
        ayah: ayah,
        surah: surah,
        language: language,
        arabicFontSize: min(max(arabicFontSize, 20), 32),
        translationFontSize: min(max(translationFontSize, 12), 24)
    )
    let renderer = ImageRenderer(content: view)
    renderer.scale = 3.0
    return renderer.uiImage
}

/// The iOS share sheet (UIActivityViewController) as a SwiftUI sheet.
struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
