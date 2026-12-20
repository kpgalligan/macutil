import Foundation

/// Evaluates simple arithmetic typed into the root search field.
public enum Calculator {
    private static let allowed = Set("0123456789+-*/().")

    /// Returns the formatted result, or nil unless `input` is a complete arithmetic expression
    /// with at least one binary operator and a finite value.
    public static func evaluate(_ input: String) -> String? {
        guard input.allSatisfy({ allowed.contains($0) || $0.isWhitespace }) else { return nil }
        guard let tokens = tokenize(input), !tokens.isEmpty else { return nil }
        var parser = Parser(tokens: tokens)
        guard let value = parser.parseExpression(),
              parser.isAtEnd,
              parser.binaryOperations > 0,
              value.isFinite
        else { return nil }
        return format(value)
    }

    private enum Token: Equatable {
        case number(Double)
        case op(Character)
        case leftParen
        case rightParen
    }

    private static func tokenize(_ input: String) -> [Token]? {
        var tokens: [Token] = []
        var number = ""

        func flushNumber() -> Bool {
            guard !number.isEmpty else { return true }
            guard let value = Double(number) else { return false }
            tokens.append(.number(value))
            number = ""
            return true
        }

        for char in input {
            if char.isASCII, char.isNumber || char == "." {
                number.append(char)
                continue
            }
            guard flushNumber() else { return nil }
            switch char {
            case "+", "-", "*", "/":
                tokens.append(.op(char))
            case "(":
                tokens.append(.leftParen)
            case ")":
                tokens.append(.rightParen)
            default:
                guard char.isWhitespace else { return nil }
            }
        }
        guard flushNumber() else { return nil }
        return tokens
    }

    private struct Parser {
        let tokens: [Token]
        var index = 0
        var binaryOperations = 0

        init(tokens: [Token]) {
            self.tokens = tokens
        }

        var isAtEnd: Bool { index == tokens.count }

        private var peek: Token? { index < tokens.count ? tokens[index] : nil }

        mutating func parseExpression() -> Double? {
            guard var lhs = parseTerm() else { return nil }
            while case .op(let op)? = peek, op == "+" || op == "-" {
                index += 1
                guard let rhs = parseTerm() else { return nil }
                binaryOperations += 1
                lhs = op == "+" ? lhs + rhs : lhs - rhs
            }
            return lhs
        }

        private mutating func parseTerm() -> Double? {
            guard var lhs = parseUnary() else { return nil }
            while case .op(let op)? = peek, op == "*" || op == "/" {
                index += 1
                guard let rhs = parseUnary() else { return nil }
                binaryOperations += 1
                lhs = op == "*" ? lhs * rhs : lhs / rhs
            }
            return lhs
        }

        private mutating func parseUnary() -> Double? {
            if case .op("-")? = peek {
                index += 1
                guard let value = parseUnary() else { return nil }
                return -value
            }
            return parsePrimary()
        }

        private mutating func parsePrimary() -> Double? {
            guard let token = peek else { return nil }
            switch token {
            case .number(let value):
                index += 1
                return value
            case .leftParen:
                index += 1
                guard let value = parseExpression(), peek == .rightParen else { return nil }
                index += 1
                return value
            default:
                return nil
            }
        }
    }

    private static func format(_ value: Double) -> String {
        let scaled = value * 1_000_000
        var rounded = scaled.isFinite ? scaled.rounded() / 1_000_000 : value
        if rounded == 0 { rounded = 0 }
        var text = String(format: "%.6f", rounded)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text
    }
}
