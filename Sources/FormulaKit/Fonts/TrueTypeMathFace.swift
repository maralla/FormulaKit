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
        func u16(_ o: Int) -> UInt16 { (UInt16(data[o]) << 8) | UInt16(data[o + 1]) }
        func s16(_ o: Int) -> Int16 { Int16(bitPattern: u16(o)) }
        func u32(_ o: Int) -> Int {
            (Int(data[o]) << 24) | (Int(data[o + 1]) << 16) | (Int(data[o + 2]) << 8) | Int(data[o + 3])
        }
        let off0 = indexToLocFormat == 0 ? Int(u16(locaOffset + g * 2)) * 2 : u32(locaOffset + g * 4)
        let off1 =
            indexToLocFormat == 0 ? Int(u16(locaOffset + g * 2 + 2)) * 2 : u32(locaOffset + g * 4 + 4)
        guard off1 - off0 >= 10 && off1 <= glyfLength else { return MathPath() }
        let gOff = glyfOffset + off0
        let gLen = off1 - off0
        let nContours = Int(s16(gOff))
        if nContours <= 0 { return MathPath() }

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
        return path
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
        let scale = fontSize / unitsPerEm
        let adv = CGFloat(advances[Int(g)]) * scale
        let bbox = buildPath(for: g, scale: scale)?.boundingBoxOfPath ?? .zero
        let italicSlack: CGFloat = isItalicSlot ? fontSize * 0.04 : 0
        let inkRight =
            max(isCaligraphicCapital ? 0 : bbox.maxX, adv + italicSlack)
            + (isCaligraphicCapital ? inkSlackPt : 0)
        return MathGlyphMetrics(
            advanceWidth: adv,
            boundingBox: bbox,
            inkRight: inkRight,
            leftHang: max(0, -bbox.minX)
        )
    }
}
