// Tajweed.swift
// SIMPLIFIED tajweed tinting only — a visual aid, NOT a tajweed rules engine.
// The Android TajweedAnnotator applies rule-based colouring; a faithful port of its
// full rule set is out of scope for this first iOS build. This view tints a small,
// well-defined set of visible marks so the toggle has an honest effect:
//  - shaddah (ّ), maddah (ٓ), dagger alif (ٰ), subscript alef (ٖ)
//    and inverted damma (ٗ) marks: gold
//  - sukun (ْ): emerald
// Everything else renders in the default colour. README-iOS.md says this plainly.

import SwiftUI

struct TajweedText: View {
    let text: String
    let fontSize: Double
    let enabled: Bool

    // Unicode.Scalar sets, not Character sets: a combining mark clusters
    // with its base letter into one Character, so a Character-level
    // `contains` check never sees a bare mark (see `attributed` below).
    private static let goldMarks: Set<Unicode.Scalar> = [
        "\u{0651}", // shaddah ّ
        "\u{0653}", // maddah ٓ
        "\u{0670}", // dagger alif ٰ
        "\u{0656}", // subscript alef ٖ
        "\u{0657}", // inverted damma ٗ
    ]
    private static let emeraldMarks: Set<Unicode.Scalar> = [
        "\u{0652}", // sukun ْ
    ]

    var body: some View {
        if enabled {
            Text(attributed)
                // Build 6 — Amiri (bundled, registered in Info.plist
                // UIAppFonts). SwiftUI falls back to the system font if
                // the named font is missing, so this never blanks.
                .font(.custom("Amiri", size: fontSize))
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
                // NOTE: do NOT use .rightToLeft here. "trailing" follows the
                // layout direction, so in an RTL environment it means LEFT
                // — that is why the Arabic showed left-aligned. Forcing LTR
                // pins trailing to the right edge; the Arabic glyphs still
                // render right-to-left (Unicode bidi), only the alignment
                // is affected.
                .environment(\.layoutDirection, .leftToRight)
        } else {
            Text(text)
                .font(.custom("Amiri", size: fontSize))
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
                // Same as above: LTR pins trailing to the right edge.
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private var attributed: AttributedString {
        var result = AttributedString()
        // Iterate Unicode scalars, not Characters: a combining mark
        // (shaddah, maddah, sukun, …) clusters with its base letter into
        // a single Character, so `goldMarks.contains(ch)` was never true
        // for real Quran text and tinting never fired. Per-scalar runs
        // still render as one grapheme — the mark joins its base letter
        // on screen — only its colour differs.
        for scalar in text.unicodeScalars {
            var part = AttributedString(String(scalar))
            if Self.goldMarks.contains(scalar) {
                part.foregroundColor = .gold
            } else if Self.emeraldMarks.contains(scalar) {
                part.foregroundColor = .emerald
            }
            result += part
        }
        return result
    }
}

// MARK: - Tajweed rules guide (build 5)

/// Short tajweed-rules guide. Opened by a small icon in the Reader toolbar
/// (ReaderScreen) and hidden by default. Content is the 9-rule guide from
/// files/tajweed-guide-draft-2026-12-05.md, in all 6 interface languages;
/// Arabic letters are shown in each language's script (Urdu uses ہ/ی). English rule 1 is spelled
/// "Idhar (Izhar)" per the user's decision (2026-12-05).
struct TajweedGuideView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(settings.language.creditTajweedGuide)
                    .font(.title2.bold())
                    .padding(.bottom, 4)
                ForEach(Array(TajweedGuide.rules(for: settings.language).enumerated()), id: \.offset) { index, rule in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.subheadline.bold())
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.accentColor.opacity(0.15)))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(rule.title)
                                .font(.headline)
                            Text(rule.body)
                                .font(.body)
                        }
                    }
                }
            }
            .padding()
        }
    }
}

/// The 9 tajweed rules, title + explanation, in the interface language.
/// Kept in a plain function (not a @ViewBuilder) so the language switch is
/// a simple switch expression returning an array literal per case.
enum TajweedGuide {
    static func rules(for language: AppLanguage) -> [(title: String, body: String)] {
        switch language {
        case .korean: return [
            (title: "이즈하르", body: "수쿤이 있는 눈 또는 탄윈이 목에서 나는 글자(ء ه ع ح غ خ) 앞에 오면, 코 소리 없이 분명하게 읽습니다."),
            (title: "이드감", body: "ي ر م ل و ن 앞에 오는 수쿤이 있는 눈 또는 탄윈은 다음 글자에 합쳐지며, ر와 ل 앞에서는 코 소리 없이 읽습니다."),
            (title: "이클라브", body: "ب 앞에서는 수쿤이 있는 눈 또는 탄윈이 숨겨진 밈 소리로 바뀝니다."),
            (title: "이크파", body: "그 밖의 글자 앞에서는 수쿤이 있는 눈 또는 탄윈이 가벼운 코 소리와 함께 숨겨집니다."),
            (title: "칼칼라", body: "글자 ق ط ب ج د에 수쿤이 있거나 그 글자에서 멈출 때, 가벼운 울림과 함께 튀듯이 읽습니다."),
            (title: "구나", body: "샤다가 있는 눈이나 밈은 코 소리와 함께 두 박자 동안 유지합니다."),
            (title: "마드", body: "긴 모음(ا و ي)은 두 박자 동안 늘려 읽으며, 함자나 수쿤이 뒤따르면 더 길게 늘립니다."),
            (title: "밈 사키나", body: "수쿤이 있는 밈은 م 앞에서는 합쳐지고, ب 앞에서는 숨겨지며, 그 밖의 글자 앞에서는 분명하게 읽습니다."),
            (title: "무거운 글자와 가벼운 글자", body: "글자 خ ص ض غ ط ق ظ는 항상 무겁게 읽습니다; ر와 اللہ 안의 ل은 주변 모음에 따라 무겁게 또는 가볍게 읽습니다."),
        ]
        case .urdu: return [
            (title: "اظہار", body: "نون ساکنہ یا تنوین، حروفِ حلقی (ء ہ ع ح غ خ) سے پہلے، بغیر غنہ کے صاف پڑھی جاتی ہے۔"),
            (title: "ادغام", body: "ی ر م ل و ن سے پہلے نون ساکنہ یا تنوین اگلے حرف میں مل جاتی ہے، ر اور ل کے سوا غنہ کے ساتھ۔"),
            (title: "اقلاب", body: "ب سے پہلے نون ساکنہ یا تنوین چھپی ہوئی میم کی آواز میں بدل جاتی ہے۔"),
            (title: "اخفا", body: "کسی اور حرف سے پہلے نون ساکنہ یا تنوین ہلکے غنہ کے ساتھ چھپا دی جاتی ہے۔"),
            (title: "قلقلہ", body: "ق ط ب ج د حروف پر سکون ہو یا ان پر وقف کیا جائے تو ان میں ہلکی سی گونج پیدا ہوتی ہے۔"),
            (title: "غنہ", body: "شد والی نون یا میم دو حرکات تک ناک کی آواز کے ساتھ روکی جاتی ہے۔"),
            (title: "مد", body: "لمبی آواز (ا و ی) دو حرکات تک کھینچی جاتی ہے، ہمزہ یا سکون کے بعد زیادہ لمبی۔"),
            (title: "میم ساکنہ", body: "سکون والی میم، م سے پہلے مل جاتی ہے، ب سے پہلے چھپ جاتی ہے، اور کسی اور حرف سے پہلے صاف پڑھی جاتی ہے۔"),
            (title: "بھاری اور ہلکے حروف", body: "خ ص ض غ ط ق ظ حروف ہمیشہ بھاری ہوتے ہیں؛ ر اور لفظ اللہ میں ل اپنے آس پاس کی حرکات کے مطابق بھاری یا ہلکا ہوتا ہے۔"),
        ]
        case .english: return [
            (title: "Idhar (Izhar)", body: "a noon with sukoon, or a tanween, before a throat letter (ء ه ع ح غ خ) is said clearly, with no nasal sound."),
            (title: "Idgham", body: "before ي ر م ل و ن, the noon or tanween merges into the next letter, with a nasal sound except before ر and ل."),
            (title: "Iqlab", body: "before ب, the noon or tanween turns into a hidden meem sound."),
            (title: "Ikhfa", body: "before any other letter, the noon or tanween is hidden with a light nasal sound."),
            (title: "Qalqalah", body: "the letters ق ط ب ج د bounce with a slight echo when they carry sukoon, or when you stop on them."),
            (title: "Ghunnah", body: "a noon or meem with shaddah is held with a nasal sound for two counts."),
            (title: "Madd", body: "a long vowel (ا و ي) is stretched for two counts, longer when a hamzah or sukoon follows."),
            (title: "Meem Sakinah", body: "a meem with sukoon merges before م, is hidden before ب, and is said clearly before any other letter."),
            (title: "Heavy and light letters", body: "the letters خ ص ض غ ط ق ظ are always heavy; ر and the ل in اللہ are heavy or light by the vowels around them."),
        ]
        case .hindi: return [
            (title: "इज़हार", body: "सुकून वाली नून या तनवीन, गले के अक्षरों (ء ه ع ح غ خ) से पहले, बिना नाक की आवाज़ के साफ़ पढ़ी जाती है।"),
            (title: "इदग़ाम", body: "ي ر م ل و ن से पहले नून साकिन या तनवीन अगले अक्षर में मिल जाती है, र और ल के अलावा नाक की आवाज़ के साथ।"),
            (title: "इक़लाब", body: "ب से पहले नून साकिन या तनवीन छिपी हुई मीम की आवाज़ में बदल जाती है।"),
            (title: "इख़फ़ा", body: "किसी और अक्षर से पहले नून साकिन या तनवीन हल्की नाक की आवाज़ के साथ छिपा दी जाती है।"),
            (title: "क़लक़ला", body: "अक्षर ق ط ب ج د पर सुकून हो या उन पर रुकें, तो उनमें हल्की गूँज पैदा होती है।"),
            (title: "ग़ुन्ना", body: "शद्दा वाली नून या मीम दो हरकत तक नाक की आवाज़ के साथ रोकी जाती है।"),
            (title: "मद्द", body: "लंबी आवाज़ (ا و ي) दो हरकत तक खींची जाती है, हम्ज़ा या सुकून के बाद और लंबी।"),
            (title: "मीम साकिन", body: "सुकून वाली मीम, م से पहले मिल जाती है, ب से पहले छिप जाती है, और किसी और अक्षर से पहले साफ़ पढ़ी जाती है।"),
            (title: "भारी और हल्के अक्षर", body: "अक्षर خ ص ض غ ط ق ظ हमेशा भारी होते हैं; ر और अल्लाह में ل अपने आस-पास की हरकात के अनुसार भारी या हल्का होता है।"),
        ]
        case .spanish: return [
            (title: "Izhar", body: "la nun con sukun, o el tanwin, antes de una letra gutural (ء ه ع ح غ خ) se pronuncia con claridad, sin sonido nasal."),
            (title: "Idgham", body: "antes de ي ر م ل و ن, la nun con sukun o el tanwin se funde con la letra siguiente, con sonido nasal excepto antes de ر y ل."),
            (title: "Iqlab", body: "antes de ب, la nun con sukun o el tanwin se convierte en un sonido de mim oculta."),
            (title: "Ikhfa", body: "antes de cualquier otra letra, la nun con sukun o el tanwin se oculta con un leve sonido nasal."),
            (title: "Qalqalah", body: "las letras ق ط ب ج د rebotan con un ligero eco cuando llevan sukun, o cuando te detienes en ellas."),
            (title: "Ghunnah", body: "una nun o una mim con shadda se sostiene con sonido nasal durante dos tiempos."),
            (title: "Madd", body: "una vocal larga (ا و ي) se alarga dos tiempos, más cuando sigue una hamza o un sukun."),
            (title: "Mim Sakinah", body: "una mim con sukun se funde antes de م, se oculta antes de ب, y se pronuncia con claridad antes de cualquier otra letra."),
            (title: "Letras pesadas y ligeras", body: "las letras خ ص ض غ ط ق ظ son siempre pesadas; la ر y la ل en اللہ son pesadas o ligeras según las vocales que las rodean."),
        ]
        case .bengali: return [
            (title: "ইযহার", body: "সুকুনযুক্ত নূন বা তানভীন, গলার হরফ (ء ه ع ح غ خ) এর আগে, নাকের আওয়াজ ছাড়া স্পষ্টভাবে পড়া হয়।"),
            (title: "ইদগাম", body: "ي ر م ل و ن এর আগে নূন সাকিন বা তানভীন পরের হরফের সঙ্গে মিশে যায়, র ও ল ছাড়া নাকের আওয়াজসহ।"),
            (title: "ইকলাব", body: "ب এর আগে নূন সাকিন বা তানভীন লুকানো মীমের আওয়াজে পরিণত হয়।"),
            (title: "ইখফা", body: "অন্য কোনো হরফের আগে নূন সাকিন বা তানভীন হালকা নাকের আওয়াজে লুকিয়ে যায়।"),
            (title: "ক্বলক্বলা", body: "ق ط ب ج د হরফগুলোতে সুকুন থাকলে বা সেখানে থামলে হালকা প্রতিধ্বনিসহ লাফিয়ে ওঠে।"),
            (title: "গুন্নাহ", body: "শাদ্দাযুক্ত নূন বা মীম দুই মাত্রা ধরে নাকের আওয়াজসহ থামিয়ে রাখা হয়।"),
            (title: "মদ্দ", body: "দীর্ঘ স্বরধ্বনি (ا و ي) দুই মাত্রা ধরে টানা হয়, হামযা বা সুকুন পরে এলে আরও লম্বা।"),
            (title: "মীম সাকিন", body: "সুকুনযুক্ত মীম, م এর আগে মিশে যায়, ب এর আগে লুকিয়ে যায়, আর অন্য হরফের আগে স্পষ্টভাবে পড়া হয়।"),
            (title: "ভারী ও হালকা হরফ", body: "خ ص ض غ ط ق ظ হরফগুলো সবসময় ভারী; ر এবং اللہ-তে ل আশেপাশের স্বরধ্বনি অনুযায়ী ভারী বা হালকা হয়।"),
        ]
        }
    }
}
