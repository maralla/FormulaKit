import Foundation

/// STIX Two Math / Text font provider and OpenType math helpers.
enum STIX {
    // MARK: - PostScript names

    static let primaryMathPostScriptName = "STIXTwoMath-Regular"
    static let textPostScriptName = "STIXTwoText"
    static let textItalicPostScriptName = "STIXTwoText-Italic"
    static let supplementalFontsDirectoryHint = "/System/Library/Fonts/Supplemental/"

    // MARK: - Layout tuning

    enum Layout {
        static let subscriptExtraGapEm: CGFloat = 0.040
        static let scriptItalicCorrectionCapEm: CGFloat = 0.2
        static let mopRoundOpenParenHangShaveMu: CGFloat = 3.25
        static let caligraphicCapitalDelimiterKernEm: CGFloat = 0.32
        static let caligraphicScriptCapitalInkSlackEm: CGFloat = 0.18

        static let delimiterSizing = DelimiterSizing(
            requiredHeightSlackEm: 0.045,
            requiredHeightSlackMinPt: 1,
            leftRightMaxExtraScale: 1.38,
            leftRightTargetHeightMultiple: 1.06,
            bigDelimiterMaxExtraScale: 1.12,
            bigDelimiterMinHeightMultiples: [
                "big": 1.22,
                "Big": 1.78,
                "bigg": 2.40,
                "Bigg": 3.05,
            ]
        )
    }

    /// TeX Rule 18 subscript tuck for `\nolimits` big operators (em).
    ///
    /// This is a **typographic-convention choice**, not a font-metric lookup.
    /// STIX's `MATH` table is correct and *cannot* express the nesting: its
    /// integrals are drawn entirely inside their advance (`MathItalicsCorrectionInfo`
    /// = 0 for `uni222B`, 0.02em for the display variant, verified by parsing the
    /// table), and TeX Rule 18's tuck is driven by the italic correction, i.e. by
    /// ink overhanging the advance. cmex10's integral *does* overhang — its δ of
    /// 0.4444em is what produces the nested look in TeX, and KaTeX
    /// (`margin-left: -0.4445em` display / `-0.1945em` inline, cmsy10) and
    /// MathJax (pixel-measured -0.447em) reproduce exactly those values. We
    /// adopt the TeX convention for the integral family and 0 for `\sum`/`\prod`
    /// (their advance already sits right, matching KaTeX's explicit 0).
    /// A font that wants different script placement overrides this per font.
    static func bigOperatorSubTuckEm(character: String, displayStyle: Bool) -> CGFloat {
        switch character {
        case "∫", "∮", "∬", "∭", "∯", "∰":
            return displayStyle ? 0.4445 : 0.1945
        default:
            return 0
        }
    }

    static func isPrimaryMathFontAvailable(forFontSize size: CGFloat) -> Bool {
        MathFont.backend.isFontAvailable(postScriptName: primaryMathPostScriptName, fontSize: size)
    }

    // MARK: - OpenType math delimiter masters

    static func openTypeMathStretchDelimiterGlyphNames(for character: String) -> [String] {
        guard let base = openTypeMathDelimiterBaseGlyphName(character) else { return [] }
        var names = [base]
        for i in 1...12 {
            names.append("\(base).s\(i)")
        }
        return names
    }

    fileprivate static func horizontalBraceGlyphNameCandidates(isOver: Bool) -> [String] {
        let base = isOver ? "uni23DE" : "uni23DF"
        var names = [base]
        for i in 1...5 {
            names.append("\(base).s\(i)")
        }
        return names
    }

    static func openTypeMatchingDelimiterGlyphName(character: String, templateGlyphName: String?) -> String? {
        guard let template = templateGlyphName, let ownBase = openTypeMathDelimiterBaseGlyphName(character) else {
            return nil
        }
        if let dot = template.lastIndex(of: "."), template[dot...].hasPrefix(".s") {
            return ownBase + String(template[dot...])
        }
        return ownBase
    }

    private static func openTypeMathDelimiterBaseGlyphName(_ character: String) -> String? {
        guard character.count == 1, let v = character.unicodeScalars.first?.value else { return nil }
        switch v {
        case 0x0028: return "parenleft"
        case 0x0029: return "parenright"
        case 0x005B: return "bracketleft"
        case 0x005D: return "bracketright"
        case 0x007B: return "braceleft"
        case 0x007D: return "braceright"
        case 0x007C: return "bar"
        case 0x2016: return "uni2016"
        case 0x2308, 0x2309, 0x230A, 0x230B: return String(format: "uni%04X", v)
        case 0x27E8: return "uni27E8"
        case 0x27E9: return "uni27E9"
        default: return nil
        }
    }

    private static func sizeSymbolPostScriptName(logicalFontName: String) -> String? {
        switch logicalFontName {
        case MathLogicalFontNames.size1Regular: return "STIXSizeOneSym-Regular"
        case MathLogicalFontNames.size2Regular: return "STIXSizeTwoSym-Regular"
        case MathLogicalFontNames.size3Regular: return "STIXSizeThreeSym-Regular"
        case MathLogicalFontNames.size4Regular: return "STIXSizeFourSym-Regular"
        default: return nil
        }
    }

    static func resolvedPostScriptFontName(
        logicalFontName: String,
        character: String,
        textMode: Bool,
        fontSize: CGFloat
    ) -> String {
        let backend = MathFont.backend
        let candidates = postScriptNameCandidates(logicalFontName: logicalFontName, textMode: textMode)
        for ps in candidates {
            guard backend.isFontAvailable(postScriptName: ps, fontSize: fontSize) else { continue }
            if character.isEmpty || backend.hasGlyph(character, postScriptName: ps, fontSize: fontSize) {
                return ps
            }
        }
        return primaryMathPostScriptName
    }

    private static func postScriptNameCandidates(logicalFontName: String, textMode: Bool) -> [String] {
        if textMode {
            return [textPostScriptName, primaryMathPostScriptName]
        }
        let logical = logicalFontName
        if logical == MathLogicalFontNames.mainItalic {
            return [textItalicPostScriptName, primaryMathPostScriptName, textPostScriptName]
        }
        if logical == MathLogicalFontNames.mathItalic {
            return [primaryMathPostScriptName, textItalicPostScriptName]
        }
        if logical == MathLogicalFontNames.mainBold || logical == MathLogicalFontNames.boldsymbolSlot
            || logical.contains(MathLogicalFontNames.boldFaceMarker)
        {
            return [primaryMathPostScriptName, textPostScriptName]
        }
        if let sym = sizeSymbolPostScriptName(logicalFontName: logical) {
            return [sym, primaryMathPostScriptName]
        }
        if logical.hasPrefix(MathLogicalFontNames.sizeFamilyPrefix) {
            return [primaryMathPostScriptName]
        }
        return [primaryMathPostScriptName, textPostScriptName]
    }

    // MARK: - ``\mathcal`` & ``\mathbb`` & ``\mathfrak``

    // The letter mappings are **font-agnostic** (they produce Unicode scalars
    // that each font resolves through its own cmap) and live in
    // ``MathGlyphNames``. Glyph *names* and variant schemes, by contrast, are
    // font-specific and are measured below against this font's binary.

    static func openTypeMathWideAccentGlyphNames(for accentCommand: String) -> [String] {
        let base: String
        switch accentCommand {
        case "\\widehat", "\\hat": base = "circumflex"
        case "\\widetilde", "\\tilde": base = "tilde"
        case "\\widecheck", "\\check": base = "caroncomb"
        case "\\overrightarrow", "\\vec": base = "uni20D7"
        case "\\overleftarrow": base = "uni20D6"
        default: return []
        }
        return (1...5).map { "\(base).s\($0)" }
    }

    // MARK: - OpenType glyph naming (measured against this font)

    /// Glyph names for slots whose glyph cannot be picked by cmap alone: the
    /// size/display variants. Letters and symbols return `nil` and resolve via
    /// cmap (this font's post table does not name them `u1D44E`-style; that
    /// convention differs between STIX builds and must not be assumed).
    ///
    /// Every name below is verified against the bundled binary's post table by
    /// the self-containment tests.
    static func openTypeGlyphName(logicalFontName: String, character: String, textMode: Bool) -> String? {
        guard !textMode, character.count == 1, let v = character.unicodeScalars.first?.value else { return nil }
        switch logicalFontName {
        case MathLogicalFontNames.size1Regular:
            return sizeSlotGlyphName(forScalar: v, character: character, sizeTier: 1)
        case MathLogicalFontNames.size2Regular:
            return sizeSlotGlyphName(forScalar: v, character: character, sizeTier: 2)
        case MathLogicalFontNames.size3Regular:
            return sizeSlotGlyphName(forScalar: v, character: character, sizeTier: 3)
        case MathLogicalFontNames.size4Regular:
            return sizeSlotGlyphName(forScalar: v, character: character, sizeTier: 4)
        case MathLogicalFontNames.mainRegular:
            // Primes re-encode to the script-size glyph; U+2034 has no `.ssty`
            // variant in this font (measured) and resolves via cmap.
            switch v {
            case 0x2032: return "minute.ssty"
            case 0x2033: return "second.ssty"
            default: return nil
            }
        default:
            return nil
        }
    }

    /// Measured from the bundled STIX Two Math `post` table: the display
    /// integrals are `uniXXXX.dsp`, while `\sum`/`\prod`/`\coprod` and the
    /// other large operators keep their `.s1` variant; `\sqrt` tiers run
    /// `.s1...s3`.
    private static func sizeSlotGlyphName(forScalar v: UInt32, character: String, sizeTier: Int) -> String? {
        if v == 0x221A { return "uni221A.s\(min(max(sizeTier, 1), 3))" }
        let variantMap: [UInt32: String] = [
            0x2211: "uni2211.s1", 0x220F: "uni220F.s1", 0x2210: "uni2210.s1",
            0x222B: "uni222B.dsp", 0x222C: "uni222C.dsp", 0x222D: "uni222D.dsp", 0x222E: "uni222E.dsp",
            0x222F: "uni222F.dsp", 0x2230: "uni2230.dsp", 0x2231: "uni2231.dsp",
            0x2232: "uni2232.dsp", 0x2233: "uni2233.dsp",
            0x22C0: "uni22C0.s1", 0x22C1: "uni22C1.s1", 0x22C2: "uni22C2.s1", 0x22C3: "uni22C3.s1",
            0x2A00: "uni2A00.s1", 0x2A01: "uni2A01.s1", 0x2A02: "uni2A02.s1",
            0x2A04: "uni2A04.s1", 0x2A06: "uni2A06.s1",
        ]
        if let op = variantMap[v] { return op }
        let candidates = openTypeMathStretchDelimiterGlyphNames(for: character)
        if candidates.count > 1 {
            let step = min(sizeTier * 2, candidates.count - 1)
            let candidate = candidates[step]
            // `bar` / `uni2016` have no small stretchy tiers in this font (measured).
            if candidate != "bar.s\(step)" && candidate != "uni2016.s\(step)" { return candidate }
        }
        return nil
    }
}

// MARK: - ``\overbrace`` / ``\underbrace``

extension STIX {
    static func makeHorizontalBraceLayout(
        provider: any MathFontProviding,
        isOver: Bool,
        layoutWidth: CGFloat,
        bodyFontSize: CGFloat,
        mathFont _: MathFontIdentifier
    ) -> MathFontHorizontalBraceLayout {
        // Font-agnostic algorithm (``MathGlyphNames``); the brace glyph-name
        // candidates are STIX's own, measured against this font's post table.
        MathGlyphNames.makeHorizontalBraceLayout(
            provider: provider,
            isOver: isOver,
            layoutWidth: layoutWidth,
            bodyFontSize: bodyFontSize,
            glyphNameCandidates: horizontalBraceGlyphNameCandidates(isOver: isOver)
        )
    }
}

/// Default backend: STIX Two Math / Text.
public struct STIXMathFontProvider: MathFontProviding {
    public init() {}
    public let identifier = MathFontIdentifier.stix

    public var layout: MathFontLayoutTuning {
        MathFontLayoutTuning(
            subscriptExtraGapEm: STIX.Layout.subscriptExtraGapEm,
            scriptItalicCorrectionCapEm: STIX.Layout.scriptItalicCorrectionCapEm,
            mopRoundOpenParenHangShaveMu: STIX.Layout.mopRoundOpenParenHangShaveMu,
            caligraphicCapitalDelimiterKernEm: STIX.Layout.caligraphicCapitalDelimiterKernEm,
            caligraphicScriptCapitalInkSlackEm: STIX.Layout.caligraphicScriptCapitalInkSlackEm
        )
    }

    public var delimiterSizing: DelimiterSizing { STIX.Layout.delimiterSizing }
    public var metrics: FontMetrics.MetricsSet {
        guard let face = MathFont.backend as? TrueTypeMathFace else {
            return FontMetrics.textstyle
        }
        // A Fei face has its own provider and metrics; never borrow them for
        // STIX. Unknown STIX-compatible faces still use their own metrics.
        return face.postScriptName.lowercased().contains("fei")
            ? FontMetrics.textstyle
            : face.fontMetrics
    }
    public var primaryMathPostScriptName: String { STIX.primaryMathPostScriptName }
    public var supplementalFontsDirectoryHint: String { STIX.supplementalFontsDirectoryHint }

    public func resolvedPostScriptFontName(
        logicalFontName: String,
        character: String,
        textMode: Bool,
        fontSize: CGFloat
    ) -> String {
        STIX.resolvedPostScriptFontName(
            logicalFontName: logicalFontName,
            character: character,
            textMode: textMode,
            fontSize: fontSize
        )
    }

    public func isPrimaryMathFontAvailable(forFontSize size: CGFloat) -> Bool {
        STIX.isPrimaryMathFontAvailable(forFontSize: size)
    }

    public func mathcalMappedLetter(_ character: Character) -> String? { MathGlyphNames.mathcalMappedLetter(character) }

    public func isCaligraphicScriptCapital(character: String, logicalFontName _: String) -> Bool {
        MathGlyphNames.isCaligraphicScriptCapital(character)
    }

    public func mathbbMappedLetter(_ character: Character) -> String? { MathGlyphNames.mathbbMappedLetter(character) }

    public func mathfrakMappedLetter(_ character: Character) -> String? {
        MathGlyphNames.mathfrakMappedLetter(character)
    }

    public func openTypeMathStretchDelimiterGlyphNames(for character: String) -> [String] {
        STIX.openTypeMathStretchDelimiterGlyphNames(for: character)
    }

    public func openTypeMatchingStretchDelimiterGlyphName(character: String, templateGlyphName: String?) -> String? {
        STIX.openTypeMatchingDelimiterGlyphName(character: character, templateGlyphName: templateGlyphName)
    }

    public func openTypeMathWideAccentGlyphNames(for accentCommand: String) -> [String] {
        STIX.openTypeMathWideAccentGlyphNames(for: accentCommand)
    }

    public func bigOperatorSubTuckEm(character: String, displayStyle: Bool) -> CGFloat {
        STIX.bigOperatorSubTuckEm(character: character, displayStyle: displayStyle)
    }

    public func openTypeGlyphName(logicalFontName: String, character: String, textMode: Bool) -> String? {
        STIX.openTypeGlyphName(logicalFontName: logicalFontName, character: character, textMode: textMode)
    }

    public func horizontalBraceLayout(
        isOver: Bool,
        layoutWidth: CGFloat,
        bodyFontSize: CGFloat,
        mathFont: MathFontIdentifier
    ) -> MathFontHorizontalBraceLayout {
        STIX.makeHorizontalBraceLayout(
            provider: self,
            isOver: isOver,
            layoutWidth: layoutWidth,
            bodyFontSize: bodyFontSize,
            mathFont: mathFont
        )
    }
}
