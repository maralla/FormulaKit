import Foundation

public final class TrueTypeMathFace: MathFontBackend, @unchecked Sendable {
    let data: Data
    public let postScriptName: String
    public let unitsPerEm: CGFloat
    let indexToLocFormat: Int16
    let numGlyphs: Int
    let locaOffset: Int
    let glyfOffset: Int
    let glyfLength: Int
    public let advances: [UInt16]
    public let cmap: [UInt32: UInt16]
    public let nameToGlyph: [String: UInt16]
    public let mathConstants: OpenTypeMathConstants?
    public let mathGlyphInfo: OpenTypeMathGlyphInfo?
    public let os2XHeightPerEm: CGFloat?

    /// x-height measured from the font's own `x` outline, in em units.
    public let xHeightPerEm: CGFloat

    /// Font-specific math metrics derived from this face's OpenType MATH
    /// table and glyph outlines. STIX and FeiMath therefore do not share
    /// Computer Modern/TeX constants.
    public let fontMetrics: FontMetrics.MetricsSet

    private struct PathCacheKey: Hashable {
        let glyph: UInt16
        let scaleBits: UInt64
    }

    private struct MetricsCacheKey: Hashable {
        let glyph: UInt16
        let fontSizeBits: UInt64
        let inkSlackBits: UInt64
        let isCaligraphicCapital: Bool
        let isItalicSlot: Bool
    }

    private var pathCache: [PathCacheKey: MathPath] = [:]
    private let pathCacheLock = NSLock()
    private let pathCacheLimit = 4096
    private var metricsCache: [MetricsCacheKey: MathGlyphMetrics] = [:]
    private let metricsCacheLock = NSLock()
    private let metricsCacheLimit = 8192

    private static let stdNames: [Int: String] = [
        11: "parenleft", 12: "parenright", 18: "slash", 61: "bracketleft",
        62: "backslash", 63: "bracketright", 94: "braceleft", 95: "bar", 96: "braceright",
    ]

    public init(path: String) throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        self.data = data

        func u16(_ o: Int) -> UInt16 {
            o + 2 <= data.count ? (UInt16(data[o]) << 8) | UInt16(data[o + 1]) : 0
        }
        func s16(_ o: Int) -> Int16 { Int16(bitPattern: u16(o)) }
        func u32(_ o: Int) -> UInt32 {
            o + 4 <= data.count
                ? (UInt32(data[o]) << 24) | (UInt32(data[o + 1]) << 16) | (UInt32(data[o + 2]) << 8)
                    | UInt32(data[o + 3])
                : 0
        }

        var tables: [String: (offset: Int, length: Int)] = [:]
        for i in 0..<Int(u16(4)) {
            let r = 12 + i * 16
            let tag = String(bytes: data[r..<(r + 4)], encoding: .ascii) ?? ""
            tables[tag] = (Int(u32(r + 8)), Int(u32(r + 12)))
        }

        let head = tables["head"]!
        let hhea = tables["hhea"]!
        let maxp = tables["maxp"]!
        let hmtx = tables["hmtx"]!
        let loca = tables["loca"]!
        let glyf = tables["glyf"]!

        let upm = Double(max(1, u16(head.offset + 18)))
        let indexToLocFormat = s16(head.offset + 50)
        let numGlyphs = Int(u16(maxp.offset + 4))
        let numHMetrics = Int(u16(hhea.offset + 34))
        let locaOffset = loca.offset
        let glyfOffset = glyf.offset
        let glyfLength = glyf.length
        self.unitsPerEm = CGFloat(upm)
        self.indexToLocFormat = indexToLocFormat
        self.numGlyphs = numGlyphs
        self.locaOffset = locaOffset
        self.glyfOffset = glyfOffset
        self.glyfLength = glyfLength

        var advs = [UInt16](repeating: 0, count: numGlyphs)
        var lastAdv: UInt16 = 0
        for g in 0..<numGlyphs {
            if g < numHMetrics { lastAdv = u16(hmtx.offset + g * 4) }
            advs[g] = lastAdv
        }
        self.advances = advs

        var cmapDict: [UInt32: UInt16] = [:]
        if let cmapTbl = tables["cmap"] {
            for i in 0..<Int(u16(cmapTbl.offset + 2)) {
                let sub = cmapTbl.offset + Int(u32(cmapTbl.offset + 8 + i * 8))
                if u16(sub) == 12 {
                    for g in 0..<Int(u32(sub + 12)) {
                        let o = sub + 16 + g * 12
                        let sCP = u32(o)
                        let eCP = u32(o + 4)
                        let sGID = u32(o + 8)
                        if eCP >= sCP && eCP - sCP < 0x10000 {
                            for cp in sCP...eCP {
                                cmapDict[cp] = UInt16(truncatingIfNeeded: sGID + (cp - sCP))
                            }
                        }
                    }
                    break
                }
            }
        }
        self.cmap = cmapDict

        var gNames: [String: UInt16] = [:]
        if let postTbl = tables["post"], u32(postTbl.offset) == 0x0002_0000 {
            let nPost = Int(u16(postTbl.offset + 32))
            let idxBase = postTbl.offset + 34
            var idxs = [Int](repeating: 0, count: nPost)
            var maxCustom = 0
            for i in 0..<nPost {
                idxs[i] = Int(u16(idxBase + i * 2))
                if idxs[i] >= 258 { maxCustom = max(maxCustom, idxs[i] - 257) }
            }
            var custom: [String] = []
            custom.reserveCapacity(maxCustom)
            var pos = idxBase + nPost * 2
            let postEnd = postTbl.offset + postTbl.length
            for _ in 0..<maxCustom {
                guard pos < postEnd else { break }
                let sLen = Int(data[pos])
                pos += 1
                guard pos + sLen <= postEnd else { break }
                custom.append(String(bytes: data[pos..<(pos + sLen)], encoding: .ascii) ?? "")
                pos += sLen
            }
            for g in 0..<min(numGlyphs, nPost) {
                let idx = idxs[g]
                if let std = Self.stdNames[idx] {
                    gNames[std] = UInt16(g)
                } else if idx >= 258 && idx - 258 < custom.count {
                    gNames[custom[idx - 258]] = UInt16(g)
                }
            }
        }
        self.nameToGlyph = gNames
        self.postScriptName =
            Self.parsePostScriptName(data: data, tables: tables)
            ?? "TrueTypeMathFace"
        let mathConstants = tables["MATH"].flatMap {
            OpenTypeMathConstants(data: data, tableOffset: $0.offset)
        }
        let mathGlyphInfo = tables["MATH"].flatMap {
            OpenTypeMathGlyphInfo(data: data, tableOffset: $0.offset)
        }
        self.mathConstants = mathConstants
        self.mathGlyphInfo = mathGlyphInfo

        let os2XHeight: Double?
        if let os2 = tables["OS/2"], os2.length >= 90 {
            let raw = Int(Int16(bitPattern: UInt16(u16(os2.offset + 86))))
            os2XHeight = raw > 0 ? Double(raw) : nil
        } else {
            os2XHeight = nil
        }
        self.os2XHeightPerEm = os2XHeight.map { CGFloat($0 / upm) }

        // The glyph header carries the same ink bounds as the outline, and
        // avoids initializing the path cache while the face is being built.
        var measuredXHeight = os2XHeight ?? (upm * 0.5)
        func glyphOffset(_ index: Int) -> Int? {
            if indexToLocFormat == 0 {
                let off = index * 2
                guard off >= 0, off + 2 <= loca.length else { return nil }
                return Int(u16(locaOffset + off)) * 2
            }
            let off = index * 4
            guard off >= 0, off + 4 <= loca.length else { return nil }
            return Int(u32(locaOffset + off))
        }
        if let xGlyph = cmapDict[0x78],
            Int(xGlyph) < numGlyphs,
            let start = glyphOffset(Int(xGlyph)),
            let end = glyphOffset(Int(xGlyph) + 1),
            end > start,
            start >= 0,
            end <= glyfLength,
            glyfOffset + start + 10 <= data.count
        {
            let yMin = Double(s16(glyfOffset + start + 4))
            let yMax = Double(s16(glyfOffset + start + 8))
            if yMax > yMin {
                measuredXHeight = yMax - yMin
            }
        }
        let xHeightPerEm = CGFloat(measuredXHeight / upm)
        self.xHeightPerEm = xHeightPerEm
        self.fontMetrics = FontMetrics.metrics(
            math: mathConstants,
            unitsPerEm: CGFloat(upm),
            xHeight: xHeightPerEm
        )
    }

    private static func parsePostScriptName(
        data: Data,
        tables: [String: (offset: Int, length: Int)]
    ) -> String? {
        guard let name = tables["name"] else { return nil }
        func u16(_ offset: Int) -> Int {
            guard offset >= 0, offset + 2 <= data.count else { return 0 }
            return (Int(data[offset]) << 8) | Int(data[offset + 1])
        }
        let count = u16(name.offset + 2)
        let strings = name.offset + u16(name.offset + 4)
        var best: (score: Int, value: String)?
        for i in 0..<count {
            let record = name.offset + 6 + i * 12
            guard record + 12 <= data.count else { break }
            let platform = u16(record)
            let encoding = u16(record + 2)
            let language = u16(record + 4)
            let nameID = u16(record + 6)
            let length = u16(record + 8)
            let offset = u16(record + 10)
            guard nameID == 6 else { continue }
            let start = strings + offset
            guard start >= 0, start + length <= data.count else { continue }
            let bytes = data[start..<(start + length)]
            let decoded: String?
            if platform == 0 || platform == 3 {
                decoded = String(bytes: bytes, encoding: .utf16BigEndian)
            } else {
                decoded =
                    String(bytes: bytes, encoding: .macOSRoman)
                    ?? String(bytes: bytes, encoding: .ascii)
            }
            guard let value = decoded, !value.isEmpty else { continue }
            let score: Int
            if platform == 3 && encoding == 1 && language == 0x0409 {
                score = 4
            } else if platform == 3 {
                score = 3
            } else if platform == 0 {
                score = 2
            } else {
                score = 1
            }
            if best == nil || score > best!.score {
                best = (score, value)
            }
        }
        return best?.value
    }

    private func readU16(_ offset: Int) -> Int {
        (Int(data[offset]) << 8) | Int(data[offset + 1])
    }

    private func readS16(_ offset: Int) -> Int {
        Int(Int16(bitPattern: UInt16(readU16(offset))))
    }

    private func readU32(_ offset: Int) -> Int {
        (Int(data[offset]) << 24)
            | (Int(data[offset + 1]) << 16)
            | (Int(data[offset + 2]) << 8)
            | Int(data[offset + 3])
    }

    public func buildPath(for glyph: UInt16, scale: CGFloat, depth: Int = 0) -> MathPath? {
        let g = Int(glyph)
        guard depth < 8, g >= 0 && g < numGlyphs else { return nil }
        let cacheKey = PathCacheKey(
            glyph: glyph,
            scaleBits: Double(scale).bitPattern
        )
        pathCacheLock.lock()
        if let cached = pathCache[cacheKey] {
            pathCacheLock.unlock()
            return cached
        }
        pathCacheLock.unlock()

        func cache(_ path: MathPath) -> MathPath {
            pathCacheLock.lock()
            if pathCache.count < pathCacheLimit {
                pathCache[cacheKey] = path
            }
            pathCacheLock.unlock()
            return path
        }

        func u16(_ o: Int) -> UInt16 { (UInt16(data[o]) << 8) | UInt16(data[o + 1]) }
        func s16(_ o: Int) -> Int16 { Int16(bitPattern: u16(o)) }
        func u32(_ o: Int) -> Int {
            (Int(data[o]) << 24) | (Int(data[o + 1]) << 16) | (Int(data[o + 2]) << 8) | Int(data[o + 3])
        }
        let off0 = indexToLocFormat == 0 ? Int(u16(locaOffset + g * 2)) * 2 : u32(locaOffset + g * 4)
        let off1 =
            indexToLocFormat == 0 ? Int(u16(locaOffset + g * 2 + 2)) * 2 : u32(locaOffset + g * 4 + 4)
        guard off1 - off0 >= 10 && off1 <= glyfLength else { return cache(MathPath()) }
        let gOff = glyfOffset + off0
        let gLen = off1 - off0
        let nContours = Int(s16(gOff))
        if nContours < 0 {
            return cache(compositePath(gOff: gOff, gLen: gLen, scale: scale, depth: depth))
        }
        if nContours == 0 { return cache(MathPath()) }

        let endPts = (0..<nContours).map { Int(u16(gOff + 10 + $0 * 2)) }
        let nPts = (endPts.last ?? -1) + 1
        guard nPts > 0 else { return MathPath() }
        var pos = gOff + 12 + nContours * 2 + Int(u16(gOff + 10 + nContours * 2))
        var flags = [UInt8](repeating: 0, count: nPts)
        var idx = 0
        while idx < nPts && pos < gOff + gLen {
            let f = data[pos]
            pos += 1
            flags[idx] = f
            idx += 1
            if (f & 0x08) != 0 && pos < gOff + gLen {
                let rep = Int(data[pos])
                pos += 1
                for _ in 0..<rep where idx < nPts {
                    flags[idx] = f
                    idx += 1
                }
            }
        }
        var xs = [CGFloat](repeating: 0, count: nPts)
        var ys = [CGFloat](repeating: 0, count: nPts)
        var curX: Int = 0
        var curY: Int = 0
        for i in 0..<nPts {
            let f = flags[i]
            if (f & 0x02) != 0 {
                let dx = Int(data[pos])
                pos += 1
                curX += (f & 0x10) != 0 ? dx : -dx
            } else if (f & 0x10) == 0 {
                curX += Int(s16(pos))
                pos += 2
            }
            xs[i] = CGFloat(curX) * scale
        }
        for i in 0..<nPts {
            let f = flags[i]
            if (f & 0x04) != 0 {
                let dy = Int(data[pos])
                pos += 1
                curY += (f & 0x20) != 0 ? dy : -dy
            } else if (f & 0x20) == 0 {
                curY += Int(s16(pos))
                pos += 2
            }
            ys[i] = CGFloat(curY) * scale
        }

        var path = MathPath()
        var start = 0
        for end in endPts {
            if end >= start {
                var pts: [(CGPoint, Bool)] = []
                for k in start...end {
                    pts.append((CGPoint(x: xs[k], y: ys[k]), (flags[k] & 0x01) != 0))
                }
                var expanded: [(CGPoint, Bool)] = []
                let m = pts.count
                for i in 0..<m {
                    let c = pts[i]
                    let nxt = pts[(i + 1) % m]
                    expanded.append(c)
                    if !c.1 && !nxt.1 {
                        expanded.append((CGPoint(x: 0.5 * (c.0.x + nxt.0.x), y: 0.5 * (c.0.y + nxt.0.y)), true))
                    }
                }
                if let firstOn = expanded.firstIndex(where: { $0.1 }) {
                    if firstOn > 0 {
                        expanded = Array(expanded[firstOn...]) + Array(expanded[..<firstOn])
                    }
                    path.move(to: expanded[0].0)
                    var i = 1
                    while i < expanded.count {
                        if expanded[i].1 {
                            path.addLine(to: expanded[i].0)
                            i += 1
                        } else {
                            let ctrl = expanded[i].0
                            let endPt = expanded[(i + 1) % expanded.count].0
                            path.addQuadCurve(to: endPt, control: ctrl)
                            i += 2
                        }
                    }
                    path.closeSubpath()
                }
            }
            start = end + 1
        }
        return cache(path)
    }

    /// Expands a TrueType composite glyph (numberOfContours < 0) into the
    /// same flattened path representation as a simple glyph. STIX uses
    /// composites for punctuation and accented letters (`:`, `…`, `ä`, …);
    /// treating them as empty is why those symbols lost pieces.
    private func compositePath(
        gOff: Int,
        gLen: Int,
        scale: CGFloat,
        depth: Int
    ) -> MathPath {
        var result = MathPath()
        var pos = gOff + 10
        let end = gOff + gLen
        var more = true
        while more {
            guard pos + 4 <= end else { break }
            let flags = readU16(pos)
            let component = readU16(pos + 2)
            pos += 4

            var arg1 = 0
            var arg2 = 0
            let argsAreXY = flags & 0x0002 != 0
            if flags & 0x0001 != 0 {
                guard pos + 4 <= end else { break }
                if argsAreXY {
                    arg1 = readS16(pos)
                    arg2 = readS16(pos + 2)
                } else {
                    arg1 = readU16(pos)
                    arg2 = readU16(pos + 2)
                }
                pos += 4
            } else {
                guard pos + 2 <= end else { break }
                if argsAreXY {
                    arg1 = Int(Int8(bitPattern: data[pos]))
                    arg2 = Int(Int8(bitPattern: data[pos + 1]))
                } else {
                    arg1 = Int(data[pos])
                    arg2 = Int(data[pos + 1])
                }
                pos += 2
            }

            var a: CGFloat = 1
            var b: CGFloat = 0
            var c: CGFloat = 0
            var d: CGFloat = 1
            if flags & 0x0008 != 0 {  // WE_HAVE_A_SCALE
                guard pos + 2 <= end else { break }
                let value = CGFloat(readS16(pos)) / 16384.0
                a = value
                d = value
                pos += 2
            } else if flags & 0x0040 != 0 {  // WE_HAVE_AN_X_AND_Y_SCALE
                guard pos + 4 <= end else { break }
                a = CGFloat(readS16(pos)) / 16384.0
                d = CGFloat(readS16(pos + 2)) / 16384.0
                pos += 4
            } else if flags & 0x0080 != 0 {  // WE_HAVE_A_TWO_BY_TWO
                guard pos + 8 <= end else { break }
                a = CGFloat(readS16(pos)) / 16384.0
                b = CGFloat(readS16(pos + 2)) / 16384.0
                c = CGFloat(readS16(pos + 4)) / 16384.0
                d = CGFloat(readS16(pos + 6)) / 16384.0
                pos += 8
            }

            guard
                let componentPath = buildPath(
                    for: UInt16(component),
                    scale: scale,
                    depth: depth + 1
                )
            else {
                more = flags & 0x0020 != 0
                continue
            }

            var dx = CGFloat(arg1)
            var dy = CGFloat(arg2)
            if argsAreXY {
                if flags & 0x0800 != 0 {  // SCALED_COMPONENT_OFFSET
                    let scaledX = a * dx + c * dy
                    let scaledY = b * dx + d * dy
                    dx = scaledX
                    dy = scaledY
                }
                dx *= scale
                dy *= scale
            } else {
                // Point-index attachment is rare in the fonts we ship. Keep
                // the component at the origin rather than dropping it; the
                // common accented/punctuation composites use XY offsets.
                dx = 0
                dy = 0
            }

            for element in componentPath.elements {
                func map(_ p: CGPoint) -> CGPoint {
                    CGPoint(
                        x: a * p.x + c * p.y + dx,
                        y: b * p.x + d * p.y + dy
                    )
                }
                switch element {
                case .moveTo(let p):
                    result.move(to: map(p))
                case .lineTo(let p):
                    result.addLine(to: map(p))
                case .quadTo(let control, let p):
                    result.addQuadCurve(to: map(p), control: map(control))
                case .closeSubpath:
                    result.closeSubpath()
                }
            }
            more = flags & 0x0020 != 0
        }
        return result
    }

    // MARK: - MathFontBackend Conformance

    public func isFontAvailable(postScriptName: String, fontSize: CGFloat) -> Bool { true }

    public func hasGlyph(_ character: String, postScriptName: String, fontSize: CGFloat) -> Bool {
        guard let sc = character.unicodeScalars.first else { return false }
        return cmap[sc.value] != nil
    }

    public func hasOpenTypeGlyph(
        named glyphName: String,
        postScriptName: String,
        fontSize: CGFloat
    )
        -> Bool
    {
        nameToGlyph[glyphName] != nil
    }

    public func measureGlyph(
        postScriptName: String,
        character: String,
        fontSize: CGFloat,
        openTypeGlyphName: String?,
        isCaligraphicCapital: Bool,
        inkSlackPt: CGFloat,
        isItalicSlot: Bool
    ) -> MathGlyphMetrics? {
        let gid: UInt16?
        if let gn = openTypeGlyphName, let id = nameToGlyph[gn] {
            gid = id
        } else if let sc = character.unicodeScalars.first {
            gid = cmap[sc.value]
        } else {
            gid = nil
        }
        guard let g = gid, Int(g) < advances.count else { return nil }
        let metricsKey = MetricsCacheKey(
            glyph: g,
            fontSizeBits: Double(fontSize).bitPattern,
            inkSlackBits: Double(inkSlackPt).bitPattern,
            isCaligraphicCapital: isCaligraphicCapital,
            isItalicSlot: isItalicSlot
        )
        metricsCacheLock.lock()
        if let cached = metricsCache[metricsKey] {
            metricsCacheLock.unlock()
            return cached
        }
        metricsCacheLock.unlock()

        let scale = fontSize / unitsPerEm
        let adv = CGFloat(advances[Int(g)]) * scale
        let bbox = buildPath(for: g, scale: scale)?.boundingBoxOfPath ?? .zero
        let italicSlack: CGFloat = isItalicSlot ? fontSize * 0.04 : 0
        let inkRight =
            max(isCaligraphicCapital ? 0 : bbox.maxX, adv + italicSlack)
            + (isCaligraphicCapital ? inkSlackPt : 0)
        let mathItalic = mathGlyphInfo?.italicCorrections[g].map {
            CGFloat($0) * scale
        }
        let metrics = MathGlyphMetrics(
            advanceWidth: adv,
            boundingBox: bbox,
            inkRight: inkRight,
            leftHang: max(0, -bbox.minX),
            italicCorrection: mathItalic
        )
        metricsCacheLock.lock()
        if metricsCache.count < metricsCacheLimit {
            metricsCache[metricsKey] = metrics
        }
        metricsCacheLock.unlock()
        return metrics
    }
}
