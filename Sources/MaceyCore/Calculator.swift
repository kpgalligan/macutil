import Foundation

/// Evaluates complete expressions and local conversions typed into the root search field.
public enum Calculator {
    public static func evaluate(_ input: String) -> String? {
        evaluate(input, now: Date())
    }

    public static func evaluate(_ input: String, now: Date, localTimeZone: TimeZone = .current) -> String? {
        guard input.utf8.prefix(4097).count <= 4096 else { return nil }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.split(whereSeparator: \.isWhitespace).contains(where: { ["in", "to"].contains($0.lowercased()) }) {
            if let result = UnitConversion.evaluate(text) { return result }
            if let result = TimeZoneConversion.evaluate(text, now: now, localTimeZone: localTimeZone) {
                return result
            }
        }
        guard let tokens = tokenize(text) else { return nil }
        var parser = Parser(tokens: tokens)
        guard let value = parser.parseExpression(depth: 0), parser.isAtEnd, parser.hasOperation else { return nil }
        return format(value.number)
    }

    private enum Token: Equatable {
        case number(Double)
        case identifier(String)
        case op(Character)
        case leftParen
        case rightParen
    }

    private static func tokenize(_ input: String) -> [Token]? {
        var tokens: [Token] = []
        var remaining = input[...]
        while let char = remaining.first {
            if char.isASCII, char.isNumber || char == "." {
                let literal = remaining.prefix { $0.isASCII && ($0.isNumber || $0 == ".") }
                guard let value = Double(literal), value.isFinite else { return nil }
                tokens.append(.number(value))
                remaining = remaining.dropFirst(literal.count)
                continue
            }
            if char.isASCII, char.isLetter {
                let name = remaining.prefix { $0.isASCII && $0.isLetter }
                tokens.append(.identifier(name.lowercased()))
                remaining = remaining.dropFirst(name.count)
                continue
            }
            remaining.removeFirst()
            switch char {
            case "+", "-", "*", "/", "^", "%": tokens.append(.op(char))
            case "(": tokens.append(.leftParen)
            case ")": tokens.append(.rightParen)
            default: guard char.isWhitespace else { return nil }
            }
        }
        return tokens
    }

    private struct Value {
        var number: Double
        var isPercentage = false
    }

    private struct Parser {
        let tokens: [Token]
        var index = 0
        var hasOperation = false

        var isAtEnd: Bool { index == tokens.count }
        private var peek: Token? { isAtEnd ? nil : tokens[index] }

        mutating func parseExpression(depth: Int) -> Value? {
            guard var lhs = parseTerm(depth: depth) else { return nil }
            while case .op(let op)? = peek, op == "+" || op == "-" {
                index += 1
                guard let rhs = parseTerm(depth: depth) else { return nil }
                let amount = rhs.isPercentage ? lhs.number * rhs.number : rhs.number
                lhs = Value(number: op == "+" ? lhs.number + amount : lhs.number - amount)
                guard lhs.number.isFinite else { return nil }
                hasOperation = true
            }
            return lhs
        }

        private mutating func parseTerm(depth: Int) -> Value? {
            guard var lhs = parseUnary(depth: depth) else { return nil }
            var previousWasPercentage = lhs.isPercentage
            while peek == .op("*") || peek == .op("/") || peek == .identifier("of") {
                guard peek != .identifier("of") || previousWasPercentage else { return nil }
                let divide = peek == .op("/")
                index += 1
                guard let rhs = parseUnary(depth: depth), !divide || rhs.number != 0 else { return nil }
                previousWasPercentage = rhs.isPercentage
                lhs = Value(number: divide ? lhs.number / rhs.number : lhs.number * rhs.number)
                guard lhs.number.isFinite else { return nil }
                hasOperation = true
            }
            return lhs
        }

        private mutating func parseUnary(depth: Int) -> Value? {
            guard depth <= 64 else { return nil }
            if peek == .op("-") {
                index += 1
                guard var value = parseUnary(depth: depth + 1) else { return nil }
                value.number = -value.number
                return value
            }
            guard var value = parsePrimary(depth: depth) else { return nil }
            if peek == .op("%") {
                guard !value.isPercentage else { return nil }
                index += 1
                value = Value(number: value.number / 100, isPercentage: true)
                hasOperation = true
            }
            if peek == .op("^") {
                index += 1
                guard let exponent = parseUnary(depth: depth + 1) else { return nil }
                value = Value(number: pow(value.number, exponent.number))
                guard value.number.isFinite else { return nil }
                hasOperation = true
            }
            return value
        }

        private mutating func parsePrimary(depth: Int) -> Value? {
            if case .number(let number)? = peek {
                index += 1
                return Value(number: number)
            }
            var function: String?
            if case .identifier(let name)? = peek {
                function = name
                index += 1
            }
            guard peek == .leftParen else { return nil }
            index += 1
            guard let argument = parseExpression(depth: depth + 1), peek == .rightParen else { return nil }
            index += 1
            guard let function else { return argument }
            let x = argument.number
            let result: Double
            switch function {
            case "sqrt": result = sqrt(x)
            case "abs": result = abs(x)
            case "round": result = x.rounded()
            case "floor": result = floor(x)
            case "ceil": result = ceil(x)
            case "ln": result = log(x)
            case "log": result = log10(x)
            case "sin": result = sin(x)
            case "cos": result = cos(x)
            case "tan": result = tan(x)
            default: return nil
            }
            guard result.isFinite else { return nil }
            hasOperation = true
            return Value(number: result)
        }
    }

    static func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        if value == value.rounded() { return String(format: "%.0f", value) }
        let rounded = (value * 1_000_000).rounded() / 1_000_000
        guard rounded != 0 else { return "0" }
        var text = String(format: "%.6f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
