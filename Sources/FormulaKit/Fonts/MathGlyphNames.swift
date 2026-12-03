import Foundation

/// **Font-agnostic** math-letter data and layout algorithms.
///
/// Everything here is independent of any particular font binary:
/// the ``mathcalMappedLetter``/``mathbbMappedLetter``/``mathfrakMappedLetter``
/// tables produce *Unicode* scalars (each font's cmap resolves them), and
/// ``makeHorizontalBraceLayout`` is an algorithm that operates purely through
/// the ``MathFontProviding``/``MathFontBackend`` interfaces, taking its
/// font-specific glyph-name candidates as a parameter.
///
/// Anything that depends on a font's actual glyph names, variant schemes, or
/// measurements belongs to that font's adapter instead — measured against that
/// font's binary (see the per-font self-containment tests).
enum MathGlyphNames {
    // MARK: - `\mathcal` (Unicode Mathematical Script capitals; lower is the
    // plain Mathematical Alphanumeric block except for the Unicode "holes")

    private static let mathcalCapitalScalars: [UnicodeScalar] = [
        UnicodeScalar(0x1D49C)!, UnicodeScalar(0x212C)!, UnicodeScalar(0x1D49E)!, UnicodeScalar(0x1D49F)!,
        UnicodeScalar(0x2130)!, UnicodeScalar(0x2131)!, UnicodeScalar(0x1D4A2)!, UnicodeScalar(0x210B)!,
        UnicodeScalar(0x2110)!, UnicodeScalar(0x1D4A5)!, UnicodeScalar(0x1D4A6)!, UnicodeScalar(0x2112)!,
        UnicodeScalar(0x2133)!, UnicodeScalar(0x1D4A9)!, UnicodeScalar(0x1D4AA)!, UnicodeScalar(0x1D4AB)!,
        UnicodeScalar(0x1D4AC)!, UnicodeScalar(0x211B)!, UnicodeScalar(0x1D4AE)!, UnicodeScalar(0x1D4AF)!,
        UnicodeScalar(0x1D4B0)!, UnicodeScalar(0x1D4B1)!, UnicodeScalar(0x1D4B2)!, UnicodeScalar(0x1D4B3)!,
        UnicodeScalar(0x1D4B4)!, UnicodeScalar(0x1D4B5)!,
    ]

    private static let mathcalLowerHoleReplacements: [UInt32: UnicodeScalar] = [
        0x1D4BA: UnicodeScalar(0x212F)!,
        0x1D4BC: UnicodeScalar(0x210A)!,
        0x1D4C4: UnicodeScalar(0x2134)!,
    ]

    static func mathcalMappedLetter(_ character: Character) -> String? {
        if let v = character.unicodeScalars.first?.value, v >= 0x41, v <= 0x5A {
            return String(mathcalCapitalScalars[Int(v - 0x41)])
        }
        if let v = character.unicodeScalars.first?.value, v >= 0x61, v <= 0x7A {
            let code = UInt32(0x1D4B6 + Int(v - 0x61))
            return String(mathcalLowerHoleReplacements[code] ?? UnicodeScalar(code)!)
        }
        return nil
    }

    static func isCaligraphicScriptCapital(_ character: String) -> Bool {
        guard character.unicodeScalars.count == 1, let u = character.unicodeScalars.first?.value else { return false }
        return mathcalCapitalScalars.contains { $0.value == u }
    }

    // MARK: - `\mathbb`

    private static let mathbbCapitalScalars: [UnicodeScalar] = [
        UnicodeScalar(0x1D538)!, UnicodeScalar(0x1D539)!, UnicodeScalar(0x2102)!, UnicodeScalar(0x1D53B)!,
        UnicodeScalar(0x1D53C)!, UnicodeScalar(0x1D53D)!, UnicodeScalar(0x1D53E)!, UnicodeScalar(0x210D)!,
        UnicodeScalar(0x1D540)!, UnicodeScalar(0x1D541)!, UnicodeScalar(0x1D542)!, UnicodeScalar(0x1D543)!,
        UnicodeScalar(0x1D544)!, UnicodeScalar(0x2115)!, UnicodeScalar(0x1D546)!, UnicodeScalar(0x2119)!,
        UnicodeScalar(0x211A)!, UnicodeScalar(0x211D)!, UnicodeScalar(0x1D54A)!, UnicodeScalar(0x1D54B)!,
        UnicodeScalar(0x1D54C)!, UnicodeScalar(0x1D54D)!, UnicodeScalar(0x1D54E)!, UnicodeScalar(0x1D54F)!,
        UnicodeScalar(0x1D550)!, UnicodeScalar(0x2124)!,
    ]

    static func mathbbMappedLetter(_ character: Character) -> String? {
        if let v = character.unicodeScalars.first?.value, v >= 0x41, v <= 0x5A {
            return String(mathbbCapitalScalars[Int(v - 0x41)])
        }
        if let v = character.unicodeScalars.first?.value, v >= 0x61, v <= 0x7A {
            return String(UnicodeScalar(0x1D552 + UInt32(v - 0x61))!)
        }
        if let v = character.unicodeScalars.first?.value, v >= 0x30, v <= 0x39 {
            return String(UnicodeScalar(0x1D7D8 + UInt32(v - 0x30))!)
        }
        return nil
    }

    // MARK: - `\mathfrak`

    private static let mathfrakCapitalScalars: [UnicodeScalar] = [
        UnicodeScalar(0x1D504)!, UnicodeScalar(0x1D505)!, UnicodeScalar(0x212D)!, UnicodeScalar(0x1D507)!,
        UnicodeScalar(0x1D508)!, UnicodeScalar(0x1D509)!, UnicodeScalar(0x1D50A)!, UnicodeScalar(0x210C)!,
        UnicodeScalar(0x2111)!, UnicodeScalar(0x1D50D)!, UnicodeScalar(0x1D50E)!, UnicodeScalar(0x1D50F)!,
        UnicodeScalar(0x1D510)!, UnicodeScalar(0x1D511)!, UnicodeScalar(0x1D512)!, UnicodeScalar(0x1D513)!,
        UnicodeScalar(0x1D514)!, UnicodeScalar(0x211C)!, UnicodeScalar(0x1D516)!, UnicodeScalar(0x1D517)!,
        UnicodeScalar(0x1D518)!, UnicodeScalar(0x1D519)!, UnicodeScalar(0x1D51A)!, UnicodeScalar(0x1D51B)!,
        UnicodeScalar(0x1D51C)!, UnicodeScalar(0x2128)!,
    ]

    static func mathfrakMappedLetter(_ character: Character) -> String? {
        if let v = character.unicodeScalars.first?.value, v >= 0x41, v <= 0x5A {
            return String(mathfrakCapitalScalars[Int(v - 0x41)])
        }
        if let v = character.unicodeScalars.first?.value, v >= 0x61, v <= 0x7A {
            return String(UnicodeScalar(0x1D51E + UInt32(v - 0x61))!)
        }
        return nil
    }

    // MARK: - Horizontal brace layout (font-agnostic algorithm)

    /// Picks and scales the brace glyph for `\overbrace`/`\underbrace`.
    /// `glyphNameCandidates` must come from the **font's own** adapter (the
    /// names and their tier count are font-specific, measured against that
    /// font's `post` table); everything else runs through the provider/backend.
    static func makeHorizontalBraceLayout(
        provider: any MathFontProviding,
        isOver: Bool,
        layoutWidth: CGFloat,
        bodyFontSize: CGFloat,
        glyphNameCandidates: [String]
    ) -> MathFontHorizontalBraceLayout {
        let character = isOver ? "\u{23DE}" : "\u{23DF}"
        let logical = MathLogicalFontNames.mainRegular
        let psName = provider.resolvedPostScriptFontName(
            logicalFontName: logical,
            character: character,
            textMode: false,
            fontSize: bodyFontSize
        )
        let backend = MathFont.backend
        let maxScale = provider.delimiterSizing.leftRightMaxExtraScale

        if provider.isPrimaryMathFontAvailable(forFontSize: bodyFontSize) {
            let names = glyphNameCandidates.filter {
                backend.hasOpenTypeGlyph(named: $0, postScriptName: psName, fontSize: bodyFontSize)
            }
            if !names.isEmpty {
                func inkMetrics(_ gn: String) -> (w: CGFloat, bbox: CGRect)? {
                    guard
                        let m = backend.measureGlyph(
                            postScriptName: psName,
                            character: character,
                            fontSize: bodyFontSize,
                            openTypeGlyphName: gn,
                            isCaligraphicCapital: false,
                            inkSlackPt: 0,
                            isItalicSlot: false
                        )
                    else { return nil }
                    return (max(m.boundingBox.width, m.advanceWidth), m.boundingBox)
                }

                var pick: (name: String, w: CGFloat)?
                for name in names {
                    if let m = inkMetrics(name), m.w * maxScale >= layoutWidth - 0.25 {
                        pick = (name, m.w)
                        break
                    }
                }
                if pick == nil, let last = names.last, let m = inkMetrics(last) {
                    pick = (last, m.w)
                }
                if let (glyphName, w0) = pick {
                    let scale = min(maxScale, layoutWidth / max(w0, 0.0001))
                    let effectiveFontSize = bodyFontSize * scale
                    if let mDraw = backend.measureGlyph(
                        postScriptName: psName,
                        character: character,
                        fontSize: effectiveFontSize,
                        openTypeGlyphName: glyphName,
                        isCaligraphicCapital: false,
                        inkSlackPt: 0,
                        isItalicSlot: false
                    ) {
                        let bbox = mDraw.boundingBox
                        let cx = (bbox.minX + bbox.maxX) / 2
                        return MathFontHorizontalBraceLayout(
                            drawString: character,
                            logicalFontName: logical,
                            pointSize: effectiveFontSize,
                            coreTextGlyphName: glyphName,
                            layoutWidth: layoutWidth,
                            height: bbox.maxY,
                            depth: -bbox.minY,
                            textOriginOffsetX: layoutWidth / 2 - cx
                        )
                    }
                }
            }
        }

        // Fallback to cmap glyph
        guard
            let m0 = backend.measureGlyph(
                postScriptName: psName,
                character: character,
                fontSize: bodyFontSize,
                openTypeGlyphName: nil,
                isCaligraphicCapital: false,
                inkSlackPt: 0,
                isItalicSlot: false
            )
        else {
            return MathFontHorizontalBraceLayout(
                drawString: character,
                logicalFontName: logical,
                pointSize: bodyFontSize,
                coreTextGlyphName: nil,
                layoutWidth: layoutWidth,
                height: 0,
                depth: 0,
                textOriginOffsetX: layoutWidth / 2
            )
        }
        let w0 = max(m0.boundingBox.width, m0.advanceWidth)
        let scale = min(maxScale, layoutWidth / max(w0, 0.0001))
        let effective = bodyFontSize * scale
        let mDraw =
            backend.measureGlyph(
                postScriptName: psName,
                character: character,
                fontSize: effective,
                openTypeGlyphName: nil,
                isCaligraphicCapital: false,
                inkSlackPt: 0,
                isItalicSlot: false
            ) ?? m0
        let bbox = mDraw.boundingBox
        let cx = (bbox.minX + bbox.maxX) / 2
        return MathFontHorizontalBraceLayout(
            drawString: character,
            logicalFontName: logical,
            pointSize: effective,
            coreTextGlyphName: nil,
            layoutWidth: layoutWidth,
            height: bbox.maxY,
            depth: -bbox.minY,
            textOriginOffsetX: layoutWidth / 2 - cx
        )
    }
}
