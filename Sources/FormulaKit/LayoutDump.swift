import Foundation

extension MathCompositeLayout {
    /// A canonical text form of the layout: box, then every run in order with
    /// its face, size and baseline origin, then the decoration path.
    ///
    /// Two callers that render the same TeX must produce the same dump — which
    /// answers "does the host lay this out the same way FormulaKit's own test does?"
    /// a string comparison instead of a screenshot.
    public var layoutDump: String {
        var lines: [String] = []
        let box = rootBox
        lines.append(
            String(
                format: "box w=%.3f h=%.3f d=%.3f",
                Double(box.width),
                Double(box.height),
                Double(box.depth)
            )
        )
        for (index, run) in textRuns.enumerated() {
            var line = String(
                format: "run[%d] %@ face=%@ size=%.3f x=%.3f y=%.3f",
                index,
                run.string,
                run.fontName,
                Double(run.fontSize),
                Double(run.baselineOrigin.x),
                Double(run.baselineOrigin.y)
            )
            if let ot = run.openTypeMathGlyphName {
                line += String(format: " ot=%@", ot)
            }
            lines.append(line)
        }
        for (index, element) in decorationPath.elements.enumerated() {
            switch element {
            case .moveTo(let p):
                lines.append(String(format: "path[%d] move %.3f %.3f", index, Double(p.x), Double(p.y)))
            case .lineTo(let p):
                lines.append(String(format: "path[%d] line %.3f %.3f", index, Double(p.x), Double(p.y)))
            case .quadTo(let c, let p):
                lines.append(
                    String(
                        format: "path[%d] quad %.3f %.3f %.3f %.3f",
                        index,
                        Double(c.x),
                        Double(c.y),
                        Double(p.x),
                        Double(p.y)
                    )
                )
            case .closeSubpath:
                lines.append("path[\(index)] close")
            }
        }
        return lines.joined(separator: "\n")
    }
}
