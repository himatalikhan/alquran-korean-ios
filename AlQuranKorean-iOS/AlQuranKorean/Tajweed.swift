// Tajweed.swift
// SIMPLIFIED tajweed tinting only — a visual aid, NOT a tajweed rules engine.
// The Android TajweedAnnotator applies rule-based colouring; a faithful port of its
// full rule set is out of scope for this first iOS build. This view tints a small,
// well-defined set of visible marks so the toggle has an honest effect:
//  - shaddah (ّ) and maddah (ٓ) marks: gold
//  - sukun (ْ): emerald
// Everything else renders in the default colour. README-iOS.md says this plainly.

import SwiftUI

struct TajweedText: View {
    let text: String
    let fontSize: Double
    let enabled: Bool

    private static let goldMarks: Set<Character> = ["ّ", "ٓ", "ٰ", "ٖ", "ٗ"]
    private static let emeraldMarks: Set<Character> = ["ْ"]

    var body: some View {
        if enabled {
            Text(attributed)
                .font(.system(size: fontSize))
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
                .font(.system(size: fontSize))
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
                // Same as above: LTR pins trailing to the right edge.
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private var attributed: AttributedString {
        var result = AttributedString()
        for ch in text {
            var part = AttributedString(String(ch))
            if Self.goldMarks.contains(ch) {
                part.foregroundColor = .gold
            } else if Self.emeraldMarks.contains(ch) {
                part.foregroundColor = .emerald
            }
            result += part
        }
        return result
    }
}
