import Foundation

/// The font-unit constants in an OpenType `MATH` table.
///
/// These are the values the font designer supplied for math layout; they are
/// not interchangeable between fonts. STIX and FeiMath, for example, have
/// different accent and glyph metrics even where their MATH constants agree.
public struct OpenTypeMathConstants: Sendable {
    public let values: [String: Int]

    public subscript(_ name: String) -> Int {
        values[name] ?? 0
    }

    private static let valueFields = [
        "MathLeading",
        "AxisHeight",
        "AccentBaseHeight",
        "FlattenedAccentBaseHeight",
        "SubscriptShiftDown",
        "SubscriptTopMax",
        "SubscriptBaselineDropMin",
        "SuperscriptShiftUp",
        "SuperscriptShiftUpCramped",
        "SuperscriptBottomMin",
        "SuperscriptBaselineDropMax",
        "SubSuperscriptGapMin",
        "SuperscriptBottomMaxWithSubscript",
        "SpaceAfterScript",
        "UpperLimitGapMin",
        "UpperLimitBaselineRiseMin",
        "LowerLimitGapMin",
        "LowerLimitBaselineDropMin",
        "StackTopShiftUp",
        "StackTopDisplayStyleShiftUp",
        "StackBottomShiftDown",
        "StackBottomDisplayStyleShiftDown",
        "StackGapMin",
        "StackDisplayStyleGapMin",
        "StretchStackTopShiftUp",
        "StretchStackBottomShiftDown",
        "StretchStackGapAboveMin",
        "StretchStackGapBelowMin",
        "FractionNumeratorShiftUp",
        "FractionNumeratorDisplayStyleShiftUp",
        "FractionDenominatorShiftDown",
        "FractionDenominatorDisplayStyleShiftDown",
        "FractionNumeratorGapMin",
        "FractionNumDisplayStyleGapMin",
        "FractionRuleThickness",
        "FractionDenominatorGapMin",
        "FractionDenomDisplayStyleGapMin",
        "SkewedFractionHorizontalGap",
        "SkewedFractionVerticalGap",
        "OverbarVerticalGap",
        "OverbarRuleThickness",
        "OverbarExtraAscender",
        "UnderbarVerticalGap",
        "UnderbarRuleThickness",
        "UnderbarExtraDescender",
        "RadicalVerticalGap",
        "RadicalDisplayStyleVerticalGap",
        "RadicalRuleThickness",
        "RadicalExtraAscender",
        "RadicalKernBeforeDegree",
        "RadicalKernAfterDegree",
    ]

    public init?(data: Data, tableOffset: Int) {
        func u16(_ offset: Int) -> Int? {
            guard offset >= 0, offset + 2 <= data.count else { return nil }
            return (Int(data[offset]) << 8) | Int(data[offset + 1])
        }
        func s16(_ offset: Int) -> Int? {
            guard let raw = u16(offset) else { return nil }
            return Int(Int16(bitPattern: UInt16(raw)))
        }

        guard let major = u16(tableOffset), major == 1,
            let constantsOffset = u16(tableOffset + 4), constantsOffset > 0
        else {
            return nil
        }

        var pos = tableOffset + constantsOffset
        var values: [String: Int] = [:]
        func takeS16(_ name: String) -> Bool {
            guard let value = s16(pos) else { return false }
            values[name] = value
            pos += 2
            return true
        }
        func takeU16(_ name: String) -> Bool {
            guard let value = u16(pos) else { return false }
            values[name] = value
            pos += 2
            return true
        }
        func takeValue(_ name: String) -> Bool {
            guard let value = s16(pos), u16(pos + 2) != nil else { return false }
            values[name] = value
            pos += 4
            return true
        }

        guard takeS16("ScriptPercentScaleDown"),
            takeS16("ScriptScriptPercentScaleDown"),
            takeU16("DelimitedSubFormulaMinHeight"),
            takeU16("DisplayOperatorMinHeight")
        else {
            return nil
        }
        for name in Self.valueFields {
            guard takeValue(name) else { return nil }
        }
        guard takeU16("RadicalDegreeBottomRaisePercent") else {
            return nil
        }
        self.values = values
    }
}

/// Glyph-level MATH data used for optical placement: italic correction and
/// top-accent attachment. Values are in font design units.
public struct OpenTypeMathGlyphInfo: Sendable {
    public let italicCorrections: [UInt16: Int]
    public let topAccentAttachments: [UInt16: Int]

    public init?(data: Data, tableOffset: Int) {
        func u16(_ offset: Int) -> Int? {
            guard offset >= 0, offset + 2 <= data.count else { return nil }
            return (Int(data[offset]) << 8) | Int(data[offset + 1])
        }
        func s16(_ offset: Int) -> Int? {
            guard let raw = u16(offset) else { return nil }
            return Int(Int16(bitPattern: UInt16(raw)))
        }
        func coverage(_ offset: Int) -> [UInt16]? {
            guard let format = u16(offset), let count = u16(offset + 2) else {
                return nil
            }
            if format == 1 {
                var glyphs: [UInt16] = []
                glyphs.reserveCapacity(count)
                for i in 0..<count {
                    guard let glyph = u16(offset + 4 + i * 2) else { return nil }
                    glyphs.append(UInt16(glyph))
                }
                return glyphs
            }
            if format == 2 {
                var byIndex: [Int: UInt16] = [:]
                var maxIndex = -1
                for i in 0..<count {
                    let record = offset + 4 + i * 6
                    guard let start = u16(record), let end = u16(record + 2),
                        let firstIndex = u16(record + 4), start <= end
                    else {
                        return nil
                    }
                    for glyph in start...end {
                        let index = firstIndex + glyph - start
                        byIndex[index] = UInt16(glyph)
                        maxIndex = max(maxIndex, index)
                    }
                }
                guard maxIndex >= 0 else { return [] }
                return (0...maxIndex).compactMap { byIndex[$0] }
            }
            return nil
        }
        func records(
            base: Int,
            tableOffset: Int
        ) -> [UInt16: Int]? {
            guard tableOffset > 0,
                let coverageOffset = u16(base + tableOffset),
                let count = u16(base + tableOffset + 2),
                let glyphs = coverage(base + coverageOffset)
            else {
                return nil
            }
            var result: [UInt16: Int] = [:]
            let recordsStart = base + tableOffset + 4
            for i in 0..<min(count, glyphs.count) {
                guard let value = s16(recordsStart + i * 4) else { return nil }
                result[glyphs[i]] = value
            }
            return result
        }

        guard let glyphInfoOffset = u16(tableOffset + 6), glyphInfoOffset > 0 else {
            return nil
        }
        let base = tableOffset + glyphInfoOffset
        guard let italicOffset = u16(base), let topAccentOffset = u16(base + 2) else {
            return nil
        }
        self.italicCorrections = records(base: base, tableOffset: italicOffset) ?? [:]
        self.topAccentAttachments = records(base: base, tableOffset: topAccentOffset) ?? [:]
    }
}
