import Foundation

// Evaluate.swift — numeric evaluation of TeX math expressions.
//
// `FormulaKit.parse` turns LaTeX into a `ParseNode` tree for *typesetting*;
// this file walks the same tree to produce a **number**, which is what a
// chart plotter needs: sample the formula at many x and draw the curve.
//
//   let f = try FormulaKit.evaluate("\\frac{e^{x}}{1 + e^{x}}", ["x": 0.0])  // 0.5
//   let g = try FormulaKit.evaluate("x^2 + y^2 - 1", ["x": 0.5, "y": 0.25])
//
// Shape of the walk
// -----------------
// A TeX tree is a *sequence* of atoms (`x`, `+`, `^2`, `\frac{a}{b}`, …),
// not an infix AST — so the evaluator flattens each sequence to a value with
// an operator-precedence stack, then applies the few constructs that consume
// their neighbour:
//
//   * `\sum_{i=1}^{n} body` / `\prod_{i=1}^{n} body` — the body is the next
//     atom in the sequence; the index is bound in a child scope.
//   * `\operatorname{softmax}(x)` — the name comes from the operator and the
//     argument from the following parenthesised group.
//   * `\sin x`, `\sin(x)`, `\sin^2 x`, `\log_2 x` — the argument is the next
//     atom; a superscript is a power of the result, a subscript is the log
//     base.
//   * implicit multiplication: `2x`, `2\exp(x)`, `(x+1)(x-1)`, `x y`.
//
// Unknown names evaluate to NaN rather than throwing, so a plotter can sample
// a whole curve and let the finite points through. Pass `errorOnUnbound: true`
// to get a throw instead.

public struct EvaluateError: Error, CustomStringConvertible, Equatable, Sendable {
    public let message: String

    public var description: String { "FormulaKit evaluate error: \(message)" }

    init(_ message: String) {
        self.message = message
    }
}

/// Tree-walking evaluator for ``ParseNode``.
public struct Evaluator: Sendable {
    /// Variable bindings, e.g. `["x": 0.5]`.
    public var variables: [String: Double]
    /// Throw (rather than return NaN) when an expression references a name
    /// that is not bound and is not a known constant or function.
    public var errorOnUnbound: Bool
    /// Maximum integer span accepted by a `\sum`/`\prod` limit. A typo like
    /// `\sum_{i=1}^{10^{9}}` would otherwise hang; the guard makes it NaN.
    public var maxIterations: Int

    public init(
        variables: [String: Double] = [:],
        errorOnUnbound: Bool = false,
        maxIterations: Int = 100_000
    ) {
        self.variables = variables
        self.errorOnUnbound = errorOnUnbound
        self.maxIterations = maxIterations
    }

    // MARK: - Entry point

    /// Evaluates a parse tree to a number.
    public mutating func evaluate(_ node: ParseNode) throws -> Double {
        try sequenceValue([node])
    }

    // MARK: - Sequence walk

    /// Evaluates a left-to-right sequence of atoms with operator precedence.
    private mutating func sequenceValue(_ nodes: [ParseNode]) throws -> Double {
        // A single group/root is just its contents.
        if nodes.count == 1, let only = nodes.first, only.type == .root || only.type == .group {
            return try sequenceValue(only.children)
        }
        if nodes.isEmpty { return .nan }

        var values: [Double] = []
        var ops: [String] = []

        func precedence(_ op: String) -> Int {
            switch op {
            case "=", "≠", "<", ">", "≤", "≥", "≈": return 1
            case "+", "-", "±", "∓": return 2
            case "*", "×", "÷", "/", "·", "⋅": return 3
            case "^": return 4
            default: return 0
            }
        }

        func apply() {
            guard let op = ops.popLast(), values.count >= 2 else { return }
            let rhs = values.removeLast()
            let lhs = values.removeLast()
            values.append(Evaluator.applyBinary(op, lhs, rhs))
        }

        var index = 0
        var previousWasOperand = false

        while index < nodes.count {
            let node = nodes[index]

            // TeX spacing/size commands (`\,`, `\;`, `\quad`, `\bigl(`,
            // …) carry layout intent only; they are not operands and must
            // not introduce a NaN into numeric evaluation (for example
            // `T\,(...)`).
            if node.type == .symbol,
                node.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                index += 1
                continue
            }
            if node.type == .function, isIgnoredLayoutCommand(node.value) {
                index += 1
                // A layout command between two operands is still an
                // implicit multiplication boundary: `T\,(...)` means
                // `T * (...)`.
                if previousWasOperand, index < nodes.count,
                    isOperandStart(nodes[index])
                {
                    ops.append("*")
                }
                continue
            }

            // ---- operators -------------------------------------------------
            if let op = operatorText(node) {
                let unary = !previousWasOperand && (op == "-" || op == "+" || op == "±" || op == "∓")
                if unary {
                    guard index + 1 < nodes.count else { index += 1; continue }
                    let operand = try sequenceValue([nodes[index + 1]])
                    values.append(op == "-" ? -operand : operand)
                    index += 2
                    previousWasOperand = true
                    continue
                }
                while let top = ops.last, precedence(top) >= precedence(op) { apply() }
                ops.append(op)
                index += 1
                previousWasOperand = false
                continue
            }

            // ---- scripts: `x^2`, `e^{-x}`, `\sin^2 x`, `\log_2 x` ----------
            if node.type == .function && (node.value == "supsub" || node.value.hasPrefix("supsub")) {
                let (value, consumed) = try evaluateScript(node, following: Array(nodes.dropFirst(index + 1)))
                values.append(value)
                index += 1 + consumed
                previousWasOperand = true
                continue
            }

            // ---- big operators: `\sum_{i=1}^{n} body` ----------------------
            if node.type == .symbol, node.value == "∑" || node.value == "∏" {
                // Limits are attached to this node by `supsub` — which means
                // the symbol is the *child* of a supsub node; a bare `∑` has
                // no limits.
                values.append(.nan)
                index += 1
                previousWasOperand = true
                continue
            }

            // ---- functions and named operators -----------------------------
            if node.type == .symbol, isKnownFunction(node.value) {
                let (value, consumed) = try applyFunction(
                    name: node.value,
                    following: Array(nodes.dropFirst(index + 1))
                )
                values.append(value)
                index += 1 + consumed
                previousWasOperand = true
                continue
            }

            if node.type == .function, node.value == "operatorname" || node.value == "operatorname*" {
                let name = node.children.first.map(flattenedName) ?? ""
                if isKnownFunction(name) {
                    let (value, consumed) = try applyFunction(
                        name: name,
                        following: Array(nodes.dropFirst(index + 1))
                    )
                    values.append(value)
                    index += 1 + consumed
                } else if let bound = variables[name] {
                    values.append(bound)
                    index += 1
                } else {
                    values.append(.nan)
                    index += 1
                }
                previousWasOperand = true
                continue
            }

            // ---- everything else -------------------------------------------
            values.append(try value(of: node))
            index += 1
            previousWasOperand = true

            // Implicit multiplication between adjacent operands: `2x`,
            // `2(x+1)`, `(x+1)(x-1)`. The next atom starts a new operand, so
            // push a `*` that the precedence loop will apply.
            if index < nodes.count, isOperandStart(nodes[index]),
                !previousWasOperandWasOperator(nodes, index - 1, values.count)
            {
                // No explicit operator between the operand just read and the
                // next one → multiply.
                ops.append("*")
            }
        }

        while !ops.isEmpty { apply() }
        return values.last ?? .nan
    }

    /// True when the node at `index - 1` was an operand (not an operator) —
    /// i.e. implicit multiplication applies between it and the next atom.
    private func previousWasOperandWasOperator(_ nodes: [ParseNode], _ index: Int, _ valueCount: Int) -> Bool {
        guard index >= 0, index < nodes.count else { return false }
        return operatorText(nodes[index]) != nil
    }

    private func isIgnoredLayoutCommand(_ name: String) -> Bool {
        switch name {
        case "thinspace", "medspace", "thickspace", "negthinspace",
            "negmedspace", "negthickspace", "enspace", "enskip", "quad", "qquad",
            "middledelim":
            return true
        default:
            return name.hasPrefix("hspace:") || name.hasPrefix("big:")
                || name.hasPrefix("bigopen:") || name.hasPrefix("bigclose:")
                || name.hasPrefix("bigrel:")
        }
    }

    private func isOperandStart(_ node: ParseNode) -> Bool {
        if operatorText(node) != nil { return false }
        if node.type == .symbol,
            node.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return false
        }
        if node.type == .function, isIgnoredLayoutCommand(node.value) {
            return false
        }
        switch node.type {
        case .number, .symbol, .text: return true
        case .group: return !node.children.isEmpty
        case .function: return true
        case .root, .operator: return false
        case .accent, .style: return true
        case .array: return false
        case .tag, .horizBrace: return false
        }
    }

    private func operatorText(_ node: ParseNode) -> String? {
        if node.type == .operator { return node.value }
        if node.type == .symbol, Evaluator.operatorSymbols.contains(node.value) { return node.value }
        return nil
    }

    // MARK: - Scripts

    /// `x^2`, `e^{-x}`, `\sin^2 x`, `\log_2 x`, `\sum_{i=1}^{n} body`.
    private mutating func evaluateScript(
        _ node: ParseNode,
        following: [ParseNode]
    ) throws -> (value: Double, consumed: Int) {
        guard let baseNode = node.children.first else { return (.nan, 0) }
        var supNode: ParseNode? = nil
        var subNode: ParseNode? = nil
        for child in node.children.dropFirst() {
            if child.value == "sup" {
                supNode = child.children.first
            } else if child.value == "sub" {
                subNode = child.children.first
            }
        }

        let baseName = baseSymbolName(baseNode)

        // `\sum_{i=1}^{n} body` / `\prod_{i=1}^{n} body`
        if baseName == "∑" || baseName == "∏" {
            guard let sub = subNode else { return (.nan, 0) }
            guard let range = try parseLimits(sub, upper: supNode) else { return (.nan, 0) }
            let stripped = strippingIgnoredLayoutCommands(following)
            guard let bodyNode = stripped.nodes.first else { return (.nan, 0) }
            var acc = baseName == "∏" ? 1.0 : 0.0
            guard range.count <= maxIterations else { return (.nan, 1 + stripped.skipped) }
            for i in range {
                var child = self
                child.variables[subName(sub)] = Double(i)
                let term = try child.value(of: bodyNode)
                acc = baseName == "∏" ? acc * term : acc + term
            }
            return (acc, 1 + stripped.skipped)
        }

        // `\log_2 x` — the subscript is the base.
        if baseNode.type == .symbol, baseNode.value == "log", let sub = subNode {
            let base = try sequenceValue([sub])
            let stripped = strippingIgnoredLayoutCommands(following)
            guard let first = stripped.nodes.first else {
                return (.nan, stripped.skipped)
            }
            let argument = try sequenceValue([first])
            if base <= 0 || base == 1 { return (.nan, 1 + stripped.skipped) }
            return (log(argument) / log(base), 1 + stripped.skipped)
        }

        // `\sin^2 x` — the superscript is a power of the function value.
        if baseNode.type == .symbol, isKnownFunction(baseNode.value) {
            let stripped = strippingIgnoredLayoutCommands(following)
            guard let first = stripped.nodes.first else {
                return (.nan, stripped.skipped)
            }
            let argument = try sequenceValue([first])
            var result = try callFunction(baseNode.value, [argument])
            if let sup = supNode {
                let power = try sequenceValue([sup])
                result = pow(result, power)
            }
            return (result, 1 + stripped.skipped)
        }

        // `x_i` / `x_j` — a subscripted variable. Its name is the base symbol
        // plus the subscript ("x_i"); the plotter binds those by name, the
        // same way `x_1`, `x_2`, … index a class vector.
        if baseName != nil, let sub = subNode, supNode == nil {
            // The subscript may itself be a bound index (`\sum_i x_i` binds
            // `i`, so the variable name is `x_0`, `x_1`, …). Resolve it
            // through the current bindings when it is numeric, otherwise use
            // the literal symbol name.
            let subText: String
            if let n = try? sequenceValue([sub]), n.isFinite {
                subText = Evaluator.indexName(n)
            } else {
                subText = flattenedName(sub)
            }
            let name = "\(baseName ?? "x")_\(subText)"
            if let v = variables[name] { return (v, 0) }
            if errorOnUnbound { throw EvaluateError("unbound name '\(name)'") }
            return (.nan, 0)
        }

        // Plain `x^2`.
        var result = try value(of: baseNode)
        if let sup = supNode {
            let power = try sequenceValue([sup])
            result = pow(result, power)
        }
        // A subscript on an ordinary symbol is typographic; it does not
        // change the numeric value.
        return (result, 0)
    }

    private func subName(_ node: ParseNode) -> String {
        // `\sum_{i=1}^{n}` — the index is the first symbol of the subscript.
        if node.type == .group, let first = node.children.first { return subName(first) }
        if node.type == .symbol { return node.value }
        return "i"
    }

    /// Formats a bound index the way a variable name spells it (`0` → "0").
    static func indexName(_ n: Double) -> String {
        if n == n.rounded() && abs(n) < 1e15 { return String(Int(n.rounded())) }
        return String(n)
    }

    /// Parses `i=1` plus the `sup` node into `1...n`.
    private mutating func parseLimits(
        _ sub: ParseNode,
        upper supNode: ParseNode?
    ) throws -> ClosedRange<Int>? {
        let children = sub.type == .group ? sub.children : [sub]
        // `i=1` or just `i`
        guard let eqIndex = children.firstIndex(where: { $0.type == .operator && $0.value == "=" }) else {
            return nil
        }
        let after = Array(children[(eqIndex + 1)...])
        guard let lowerNode = after.first else { return nil }
        let lower = try sequenceValue([lowerNode])
        guard lower.isFinite else { return nil }
        var upper = lower
        if let supNode {
            let hi = try sequenceValue([supNode])
            if hi.isFinite { upper = hi }
        }
        let lo = Int(lower.rounded())
        let hi = Int(upper.rounded())
        guard hi >= lo else { return nil }
        return lo...hi
    }

    // MARK: - Function application

    /// Applies a named function to the next atom(s) in the sequence.
    /// Returns the value and how many nodes were consumed.
    private mutating func applyFunction(
        name: String,
        following: [ParseNode]
    ) throws -> (value: Double, consumed: Int) {
        let stripped = strippingIgnoredLayoutCommands(following)
        let skipped = stripped.skipped
        guard let first = stripped.nodes.first else {
            // A bare function name with no argument — not numeric.
            return (.nan, skipped)
        }
        // A parenthesised argument list: `\max(x, y)`, `\sin(x)`.
        if first.type == .function, first.value == "leftright" {
            let args = try arguments(in: first)
            if name == "max" || name == "min" {
                guard let v = name == "max" ? args.max() : args.min() else {
                    return (.nan, 1 + skipped)
                }
                return (v, 1 + skipped)
            }
            return (try callFunction(name, args), 1 + skipped)
        }
        // A group: `\sin{x}`, `\max{x, y}`.
        if first.type == .group {
            let args = try groupArguments(first)
            if name == "max" || name == "min" {
                guard let v = name == "max" ? args.max() : args.min() else {
                    return (.nan, 1 + skipped)
                }
                return (v, 1 + skipped)
            }
            return (try callFunction(name, args), 1 + skipped)
        }
        // A single atom: `\sin x`.
        let v = try sequenceValue([first])
        return (try callFunction(name, [v]), 1 + skipped)
    }

    /// Splits `\left( … \right)` into comma-separated arguments.
    private mutating func arguments(in leftRight: ParseNode) throws -> [Double] {
        guard leftRight.children.count >= 3 else { return [] }
        let body = Array(leftRight.children[1..<(leftRight.children.count - 1)])
        return try commaSplit(body)
    }

    private mutating func groupArguments(_ group: ParseNode) throws -> [Double] {
        try commaSplit(group.children)
    }

    private mutating func commaSplit(_ nodes: [ParseNode]) throws -> [Double] {
        // A `\left( … \right)` body arrives as a single group containing the
        // commas; descending into it is what makes `\max(x, y)` see two args.
        if nodes.count == 1, nodes[0].type == .group {
            return try commaSplit(nodes[0].children)
        }
        var out: [Double] = []
        var current: [ParseNode] = []
        for node in nodes {
            if node.type == .symbol && node.value == "," {
                out.append(try sequenceValue(current))
                current = []
            } else {
                current.append(node)
            }
        }
        if !current.isEmpty { out.append(try sequenceValue(current)) }
        return out
    }

    private mutating func callFunction(_ name: String, _ args: [Double]) throws -> Double {
        guard let first = args.first else { return .nan }
        switch name {
        case "sin": return sin(first)
        case "cos": return cos(first)
        case "tan": return tan(first)
        case "cot": return 1 / tan(first)
        case "sec": return 1 / cos(first)
        case "csc": return 1 / sin(first)
        case "arcsin", "asin": return asin(first)
        case "arccos", "acos": return acos(first)
        case "arctan", "atan": return atan(first)
        case "sinh": return sinh(first)
        case "cosh": return cosh(first)
        case "tanh": return tanh(first)
        case "coth": return 1 / tanh(first)
        case "sech": return 1 / cosh(first)
        case "csch": return 1 / sinh(first)
        case "arsinh", "asinh": return asinh(first)
        case "arcosh", "acosh": return acosh(first)
        case "artanh", "atanh": return atanh(first)
        case "ln": return log(first)
        case "log": return log10(first)
        case "lg": return log10(first)
        case "log2": return log2(first)
        case "exp": return exp(first)
        case "sqrt": return first.squareRoot()
        case "abs": return abs(first)
        case "sgn", "sign": return first > 0 ? 1 : (first < 0 ? -1 : 0)
        case "floor": return floor(first)
        case "ceil": return ceil(first)
        case "round": return first.rounded()
        case "max": return args.max() ?? .nan
        case "min": return args.min() ?? .nan
        case "erf": return erf(first)
        case "sigmoid": return 1 / (1 + exp(-first))
        case "relu": return max(0, first)
        case "softplus": return log1p(exp(-abs(first))) + max(first, 0)
        case "gelu": return 0.5 * first * (1 + erf(first / 2.0.squareRoot()))
        case "swish", "silu": return first / (1 + exp(-first))
        case "softmax": return 1 / (1 + exp(-first))
        default: return .nan
        }
    }

    // MARK: - Atom values

    /// Evaluates a single atom.
    private mutating func value(of node: ParseNode) throws -> Double {
        switch node.type {
        case .root, .group:
            return try sequenceValue(node.children)

        case .number:
            return Double(node.value) ?? .nan

        case .operator:
            return .nan

        case .symbol:
            if let v = variables[node.value] { return v }
            if let v = Evaluator.constants[node.value] { return v }
            // TeX parses `\frac12` as symbols `1` and `2` — a single digit
            // is a number, not a variable name.
            if node.value.count == 1, let digit = node.value.first, digit.isNumber {
                return Double(String(digit)) ?? .nan
            }
            if isKnownFunction(node.value) { return .nan }
            if errorOnUnbound { throw EvaluateError("unbound name '\(node.value)'") }
            return .nan

        case .text:
            let name = node.value.trimmingCharacters(in: .whitespaces)
            if let v = variables[name] { return v }
            if let v = Evaluator.constants[name] { return v }
            if errorOnUnbound { throw EvaluateError("unbound name '\(name)'") }
            return .nan

        case .function:
            return try functionValue(node)

        case .style:
            guard let child = node.children.first else { return .nan }
            return try value(of: child)

        case .accent:
            guard let child = node.children.first else { return .nan }
            return try value(of: child)

        case .array, .tag, .horizBrace:
            return .nan
        }
    }

    /// Evaluates a `function` node that does not consume a neighbour.
    private mutating func functionValue(_ node: ParseNode) throws -> Double {
        switch node.value {
        case "supsub", "supsub:limits", "supsub:nolimits":
            // A plain `x^2` / `x_i` reached through `value(of:)` (for example
            // as the body of a `\sum`): evaluate the base and apply the
            // superscript. A sum/prod base has no value of its own here.
            guard let base = node.children.first else { return .nan }
            let baseName = baseSymbolName(base)
            if baseName == "∑" || baseName == "∏" { return .nan }
            var subName: String? = nil
            for child in node.children.dropFirst() where child.value == "sub" {
                subName = child.children.first.map(flattenedName)
            }
            var result: Double
            if let subName, node.children.contains(where: { $0.value == "sup" }) == false {
                // Resolve a bound index through the current variables.
                var resolved = subName
                if let n = variables[subName], n.isFinite {
                    resolved = Evaluator.indexName(n)
                }
                if let bound = variables["\(baseName ?? "x")_\(resolved)"] {
                    result = bound
                } else {
                    result = try value(of: base)
                }
            } else {
                result = try value(of: base)
            }
            for child in node.children.dropFirst() where child.value == "sup" {
                let exp = try sequenceValue([child.children.first ?? child])
                result = pow(result, exp)
            }
            return result

        case "frac", "dfrac", "tfrac", "cfrac", "atop":
            guard node.children.count >= 2 else { return .nan }
            let n = try sequenceValue([node.children[0]])
            let d = try sequenceValue([node.children[1]])
            return n / d

        case "sqrt":
            guard !node.children.isEmpty else { return .nan }
            let radicand = try sequenceValue([node.children[node.children.count - 1]])
            if node.children.count >= 2 {
                let degree = try sequenceValue([node.children[0]])
                if degree == 2 { return radicand.squareRoot() }
                return pow(radicand, 1 / degree)
            }
            return radicand.squareRoot()

        case "leftright":
            if node.children.count >= 3 {
                let body = Array(node.children[1..<(node.children.count - 1)])
                return try sequenceValue(body)
            }
            return try sequenceValue(node.children)

        case "operatorname", "operatorname*":
            let name = node.children.first.map(flattenedName) ?? ""
            if let v = variables[name] { return v }
            return .nan

        default:
            if isKnownFunction(node.value), let arg = node.children.first {
                let n = try sequenceValue([arg])
                return try callFunction(node.value, [n])
            }
            if let first = node.children.first {
                return try value(of: first)
            }
            return .nan
        }
    }

    private func baseSymbolName(_ node: ParseNode) -> String? {
        if node.type == .symbol { return node.value }
        if node.type == .group, let first = node.children.first { return baseSymbolName(first) }
        return nil
    }

    private func flattenedName(_ node: ParseNode) -> String {
        switch node.type {
        case .group:
            return node.children.map { flattenedName($0) }.joined()
        case .symbol, .number, .text:
            return node.value
        case .function:
            return node.children.map { flattenedName($0) }.joined()
        default:
            return ""
        }
    }

    private func isKnownFunction(_ name: String) -> Bool {
        Evaluator.functions.contains(name)
    }

    /// Removes leading layout-only commands (spaces / big delimiters) before
    /// looking for a function's argument, returning the number skipped so the
    /// caller can advance the outer sequence correctly.
    private func strippingIgnoredLayoutCommands(
        _ nodes: [ParseNode]
    ) -> (nodes: [ParseNode], skipped: Int) {
        var index = 0
        while index < nodes.count {
            let node = nodes[index]
            guard node.type == .function,
                isIgnoredLayoutCommand(node.value)
            else { break }
            index += 1
        }
        if index == 0 { return (nodes, 0) }
        return (Array(nodes[index...]), index)
    }

    private static func applyBinary(_ op: String, _ l: Double, _ r: Double) -> Double {
        switch op {
        case "+": return l + r
        case "-": return l - r
        case "*", "×", "·", "⋅": return l * r
        case "/", "÷": return l / r
        case "^": return pow(l, r)
        case "%": return fmod(l, r)
        case "=": return abs(l - r) < 1e-12 ? 1 : 0
        case "≠": return abs(l - r) < 1e-12 ? 0 : 1
        case "<": return l < r ? 1 : 0
        case ">": return l > r ? 1 : 0
        case "≤": return l <= r ? 1 : 0
        case "≥": return l >= r ? 1 : 0
        case "≈": return abs(l - r) < 1e-6 ? 1 : 0
        case "±": return l + r
        case "∓": return l - r
        default: return .nan
        }
    }

    // MARK: - Tables

    static let operatorSymbols: Set<String> = [
        "+", "-", "*", "/", "^", "%", "=", "≠", "<", ">", "≤", "≥", "≈", "×", "÷", "±", "∓", "·", "⋅",
    ]

    static let constants: [String: Double] = [
        "pi": .pi, "π": .pi,
        "tau": 2 * .pi, "τ": 2 * .pi,
        "e": 2.718281828459045,
        "phi": (1 + 5.0.squareRoot()) / 2, "φ": (1 + 5.0.squareRoot()) / 2,
        "inf": .infinity, "∞": .infinity,
    ]

    static let functions: Set<String> = [
        "sin", "cos", "tan", "cot", "sec", "csc",
        "arcsin", "arccos", "arctan", "arccot", "arcsec", "arccsc",
        "asin", "acos", "atan", "acot", "asec", "acsc",
        "sinh", "cosh", "tanh", "coth", "sech", "csch",
        "arsinh", "arcosh", "artanh", "asinh", "acosh", "atanh",
        "ln", "log", "lg", "log2", "exp", "sqrt", "abs", "sgn", "sign",
        "floor", "ceil", "round", "max", "min", "erf",
        "sigmoid", "relu", "softplus", "gelu", "swish", "silu", "softmax",
    ]
}

// MARK: - Public entry points

extension FormulaKit {
    /// Evaluates a LaTeX math expression to a number.
    ///
    /// ```swift
    /// try FormulaKit.evaluate("\\frac{1}{2}")                          // 0.5
    /// try FormulaKit.evaluate("\\frac{e^{x}}{1 + e^{x}}", ["x": 0.0])  // 0.5
    /// try FormulaKit.evaluate("x^2 + y^2 - 1", ["x": 0.5, "y": 0.25])
    /// ```
    ///
    /// - Parameters:
    ///   - expression: LaTeX source.
    ///   - variables: Numeric bindings for free variables (`x`, `n`, …).
    ///   - options: Parse options (style/font affect only typesetting).
    /// - Throws: `FormulaKit.ParseError` when the LaTeX is malformed.
    public static func evaluate(
        _ expression: String,
        _ variables: [String: Double] = [:],
        options: Options = .default
    ) throws -> Double {
        try evaluate(expression, variables: variables, options: options, errorOnUnbound: false)
    }

    /// Same as ``evaluate(_:_:options:)`` with control over unbound names.
    public static func evaluate(
        _ expression: String,
        variables: [String: Double] = [:],
        options: Options = .default,
        errorOnUnbound: Bool
    ) throws -> Double {
        let tree = try parse(expression, options: options)
        var evaluator = Evaluator(variables: variables, errorOnUnbound: errorOnUnbound)
        return try evaluator.evaluate(tree)
    }

    /// Evaluates an already-parsed tree.
    public static func evaluate(
        tree: ParseNode,
        variables: [String: Double] = [:],
        errorOnUnbound: Bool = false
    ) throws -> Double {
        var evaluator = Evaluator(variables: variables, errorOnUnbound: errorOnUnbound)
        return try evaluator.evaluate(tree)
    }

    /// True when `name` is a function the evaluator knows how to apply
    /// (`\sin`, `\exp`, `\operatorname{softmax}`, …).
    public static func isKnownFunction(_ name: String) -> Bool {
        Evaluator.functions.contains(name)
    }
}
