import Foundation
import XCTest

@testable import FormulaKit

/// Renders a layout to SVG the way hosts replay it: each text run
/// at `(baselineOrigin.x, baselineY - baselineOrigin.y)`, and the decoration
/// path as filled closed subpaths / stroked polylines.
enum Harness {
    static func svg(_ latex: String, size: CGFloat = 28, display: Bool = true) throws -> String {
        var options = FormulaKit.Options(fontSize: size)
        options.style = display ? .display : .text
        let layout = try FormulaKit.layout(latex, options: options)
        let box = layout.rootBox
        let baselineY = Double(box.height)
        let pad = 20.0
        let w = Double(box.width) + 2 * pad
        let h = Double(box.height + box.depth) + 2 * pad

        var body = ""
        var pts: [CGPoint] = []
        func flush(_ closed: Bool) {
            guard pts.count > 1 else { pts = []; return }
            let d = pts.map { "\(pad + Double($0.x)),\(pad + baselineY - Double($0.y))" }
                .joined(separator: " ")
            body +=
                closed
                ? "<polygon points=\"\(d)\" fill=\"black\"/>\n"
                : "<polyline points=\"\(d)\" fill=\"none\" stroke=\"black\" stroke-width=\"1\"/>\n"
            pts = []
        }
        for e in layout.decorationPath.elements {
            switch e {
            case .moveTo(let p): flush(false); pts = [p]
            case .lineTo(let p): pts.append(p)
            case .quadTo(let c, let p):
                let s = pts.last ?? .zero
                for i in 1...8 {
                    let t = CGFloat(i) / 8, u = 1 - t
                    pts.append(
                        CGPoint(
                            x: u * u * s.x + 2 * u * t * c.x + t * t * p.x,
                            y: u * u * s.y + 2 * u * t * c.y + t * t * p.y
                        )
                    )
                }
            case .closeSubpath: flush(true)
            }
        }
        flush(false)

        for run in layout.textRuns {
            let x = pad + Double(run.baselineOrigin.x)
            let y = pad + baselineY - Double(run.baselineOrigin.y)
            let italic = run.fontName.lowercased().contains("italic")
            let family = italic ? "STIX Two Text" : "STIX Two Math"
            let escaped = run.string
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
            body +=
                "<text x=\"\(x)\" y=\"\(y)\" font-family=\"\(family)\" "
                + "font-style=\"\(italic ? "italic" : "normal")\" "
                + "font-size=\"\(Double(run.fontSize))\">\(escaped)</text>\n"
        }
        return """
            <svg xmlns="http://www.w3.org/2000/svg" width="\(w)" height="\(h)">\
            <rect width="100%" height="100%" fill="white"/>
            \(body)</svg>

            """
    }

    static func write(_ latex: String, to name: String, size: CGFloat = 28) throws {
        try svg(latex, size: size).write(
            toFile: "/tmp/fk/\(name).svg",
            atomically: true,
            encoding: .utf8
        )
    }
}
