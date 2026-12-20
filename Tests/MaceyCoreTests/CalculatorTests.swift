import MaceyCore
import Testing

struct CalculatorTests {
    @Test(arguments: [
        ("2+2", "4"),
        ("10/4", "2.5"),
        ("1/3", "0.333333"),
        ("2*-3", "-6"),
        ("2 + 3 * 4", "14"),
        ("(2 + 3) * 4", "20"),
        ("-(2+3)*2", "-10"),
        ("1000000*1000", "1000000000"),
        (" 0.1 + 0.2 ", "0.3"),
        ("2/3", "0.666667"),
    ])
    func evaluates(input: String, expected: String) {
        #expect(Calculator.evaluate(input) == expected)
    }

    @Test(arguments: ["42", "-5", "(5)", "2+", "1/0", "abc", "", "2++", "(2+3", "2+3)", "1.2.3+1", "2 3", "0/0", "2+a"])
    func rejects(input: String) {
        #expect(Calculator.evaluate(input) == nil)
    }
}
