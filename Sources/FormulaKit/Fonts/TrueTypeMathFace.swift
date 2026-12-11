import Foundation

public final class TrueTypeMathFace: MathFontBackend, @unchecked Sendable {
    let data: Data
    let postScriptName: String
    public let unitsPerEm: CGFloat
    let indexToLocFormat: Int16
    let numGlyphs: Int
    let locaOffset: Int
    let glyfOffset: Int
    let glyfLength: Int
    public let advances: [UInt16]
    public let cmap: [UInt32: UInt16]
    public let nameToGlyph: [String: UInt16]

    /// x-height in font units, derived from the `x` glyph's outline. Used by
    /// hosts that need to match math and prose optical sizes.
    public private(set) lazy var xHeightPerEm: CGFloat = {
        guard let glyph = cmap[UInt32(UnicodeScalar("x").value)],
            let path = buildPath(for: glyph, scale: 1),
            path.boundingBoxOfPath.height > 0
        else {
            return 0.5
        }
        return path.boundingBoxOfPath.height / unitsPerEm
    }()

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
        self.postScriptName = "STIXTwoMath-Regular"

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

        self.unitsPerEm = CGFloat(max(1, u16(head.offset + 18)))
        self.indexToLocFormat = s16(head.offset + 50)
        self.numGlyphs = Int(u16(maxp.offset + 4))
        let numHMetrics = Int(u16(hhea.offset + 34))
        self.locaOffset = loca.offset
        self.glyfOffset = glyf.offset
        self.glyfLength = glyf.length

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
            // Composite glyph: replay each component outline, applying its
            // offset (and optional transform). Many punctuation/math glyphs
            // (for example U+2026 ellipsis) are stored this way; returning
            // an empty path here made them vanish while still reserving
            // their advance width.
            var pos = gOff + 10
            let end = gOff + gLen
            var path = MathPath()
            func f2dot14(_ offset: Int) -> CGFloat {
                CGFloat(Int16(bitPattern: u16(offset))) / 16384.0
            }
            var more = true
            while more && pos + 4 <= end {
                let flags = Int(u16(pos))
                let componentGlyph = Int(u16(pos + 2))
                pos += 4
                var arg1: Int
                var arg2: Int
                if (flags & 0x0001) != 0 {
                    guard pos + 4 <= end else { break }
                    arg1 = Int(Int16(bitPattern: u16(pos)))
                    arg2 = Int(Int16(bitPattern: u16(pos + 2)))
                    pos += 4
                } else {
                    guard pos + 2 <= end else { break }
                    arg1 = Int(Int8(bitPattern: data[pos]))
                    arg2 = Int(Int8(bitPattern: data[pos + 1]))
                    pos += 2
                }
                var a: CGFloat = 1
                var b: CGFloat = 0
                var c: CGFloat = 0
                var d: CGFloat = 1
                if (flags & 0x0008) != 0 {
                    guard pos + 2 <= end else { break }
                    let scaleValue = f2dot14(pos)
                    pos += 2
                    a = scaleValue
                    d = scaleValue
                } else if (flags & 0x0040) != 0 {
                    guard pos + 4 <= end else { break }
                    a = f2dot14(pos)
                    d = f2dot14(pos + 2)
                    pos += 4
                } else if (flags & 0x0080) != 0 {
                    guard pos + 8 <= end else { break }
                    a = f2dot14(pos)
                    b = f2dot14(pos + 2)
                    c = f2dot14(pos + 4)
                    d = f2dot14(pos + 6)
                    pos += 8
                }
                guard componentGlyph >= 0, componentGlyph < numGlyphs else { break }
                if let component = buildPath(
                    for: UInt16(componentGlyph),
                    scale: scale,
                    depth: depth + 1
                ) {
                    var dx = CGFloat(arg1) * scale
                    var dy = CGFloat(arg2) * scale
                    if (flags & 0x0800) != 0 {
                        let tx = a * dx + b * dy
                        let ty = c * dx + d * dy
                        dx = tx
                        dy = ty
                    }
                    path.addPath(
                        transformed(
                            component,
                            a: a,
                            b: b,
                            c: c,
                            d: d,
                            dx: dx,
                            dy: dy
                        )
                    )
                }
                more = (flags & 0x0020) != 0
            }
            return cache(path)
        }
        if nContours <= 0 { return cache(MathPath()) }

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

    private func transformed(
        _ path: MathPath,
        a: CGFloat,
        b: CGFloat,
        c: CGFloat,
        d: CGFloat,
        dx: CGFloat,
        dy: CGFloat
    ) -> MathPath {
        var result = MathPath()
        result.elements.reserveCapacity(path.elements.count)
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: a * p.x + b * p.y + dx, y: c * p.x + d * p.y + dy)
        }
        for element in path.elements {
            switch element {
            case .moveTo(let p):
                result.move(to: point(p))
            case .lineTo(let p):
                result.addLine(to: point(p))
            case .quadTo(let control, let p):
                result.addQuadCurve(to: point(p), control: point(control))
            case .closeSubpath:
                result.closeSubpath()
            }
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
        let metrics = MathGlyphMetrics(
            advanceWidth: adv,
            boundingBox: bbox,
            inkRight: inkRight,
            leftHang: max(0, -bbox.minX)
        )
        metricsCacheLock.lock()
        if metricsCache.count < metricsCacheLimit {
            metricsCache[metricsKey] = metrics
        }
        metricsCacheLock.unlock()
        return metrics
    }
}
