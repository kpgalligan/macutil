import Foundation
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
        ("2^3^2", "512"),
        ("-2^2", "-4"),
        ("2^-2", "0.25"),
        ("2^40 - 1", "1099511627775"),
        ("2^70", "1180591620717411303424"),
        ("15%", "0.15"),
        ("15% of 240", "36"),
        ("200 + 15%", "230"),
        ("200 - 10%", "180"),
        ("200 + 10% + 10%", "242"),
        ("2 * 15% of 240", "72"),
        ("200 + (-10%)", "180"),
        ("200 + 10% * 2", "200.2"),
        ("200 + abs(10%)", "200.1"),
        ("sqrt(81)", "9"),
        ("SQRT(abs(-16))^2", "16"),
        ("round(-2.5)", "-3"),
        ("floor(1.9)+ceil(1.1)", "3"),
        ("ln(1)+log(100)", "2"),
        ("sin(0)+cos(0)+tan(0)", "1"),
        ("-0.0000001*1", "0"),
        ("8 km in miles", "4.97097 mi"),
        ("1 Mi to Km", "1.609344 km"),
        ("12 in in ft", "1 ft"),
        ("1 YARD to inches", "36 in"),
        ("+1.5 metres in mm", "1500 mm"),
        (".5m in cm", "50 cm"),
        ("1 lb to kg", "0.453592 kg"),
        ("16 ounces in lbs", "1 lb"),
        ("1 kg in g", "1000 g"),
        ("90 minutes in hours", "1.5 h"),
        ("1 day to hr", "24 h"),
        ("1 min to sec", "60 s"),
        ("32F to C", "0 °C"),
        ("-40 Celsius in Fahrenheit", "-40 °F"),
        ("0°C to Kelvin", "273.15 K"),
        ("273.15 K to °c", "0 °C"),
    ])
    func evaluates(input: String, expected: String) {
        #expect(Calculator.evaluate(input) == expected)
    }

    @Test(arguments: ["42", "-5", "(5)", "2+", "1/0", "abc", "", "2++", "(2+3", "2+3)", "1.2.3+1", "2 3", "0/0", "2+a"])
    func rejects(input: String) {
        #expect(Calculator.evaluate(input) == nil)
    }

    @Test(arguments: [
        "2 of 3", "2%%", "15% of", "2 * 3 of 4", "sqrt 4", "sqrt()", "unknown(1)", "sin(1,2)",
        "sqrt(-1)", "ln(0)", "log(-1)", "(-1)^.5", "0^-1", "2^1024", "2^1024 * 0", "2^", "2^+2",
        "2 + 3 junk", "s qrt(1)", "1 2+3", "1 km to", "km to m", "1 km to kg", "1 foo in km",
        "1 m in foo", "1 m in cm now", "1mto cm", "1 m incm", "1.2.3 km in m", "1 m to cm to mm",
        "now to UTC", "now in PST", "9 in UTC", "13 pm in UTC", "0am in UTC", "24:00 in UTC",
        "9:5 in UTC", "9:60am in UTC", "12:30 UTC in Mars", "9am in New York tomorrow", "meet at 9am in UTC",
    ])
    func rejectsIncompleteOrInvalidInput(input: String) {
        #expect(Calculator.evaluate(input) == nil)
    }

    @Test func workLimits() {
        let literal = String(repeating: "9", count: 400)
        #expect(Calculator.evaluate(literal + "+1") == nil)
        #expect(Calculator.evaluate(String(repeating: "0", count: 4093) + "1+1") == "2")
        #expect(Calculator.evaluate(String(repeating: "0", count: 4094) + "1+1") == nil)
        for depth in [64, 65] {
            let expected: String? = depth == 64 ? "1" : nil
            #expect(Calculator.evaluate(String(repeating: "-", count: depth) + "1*1") == expected)
            #expect(Calculator.evaluate(String(repeating: "1^", count: depth) + "1") == expected)
            #expect(Calculator.evaluate(String(repeating: "sqrt(", count: depth) + "1" + String(repeating: ")", count: depth)) == expected)
            #expect(Calculator.evaluate(String(repeating: "(", count: depth) + "1*1" + String(repeating: ")", count: depth)) == expected)
        }
    }

    @Test(arguments: [
        ("2025-01-15", "9am New York in UTC", "2025-01-15 14:00 UTC"),
        ("2025-07-15", "9am New York in UTC", "2025-07-15 13:00 UTC"),
        ("2025-01-15", "9 AM in GMT", "2025-01-15 03:15 UTC"),
        ("2025-01-15", "12 am UTC to Tokyo", "2025-01-15 09:00 UTC+09:00"),
        ("2025-01-15", "12pm UTC in local", "2025-01-15 17:45 UTC+05:45"),
        ("2025-01-15", "now in asia/kathmandu", "2025-01-15 17:45 UTC+05:45"),
        ("2025-01-15", "now in PT", "2025-01-15 04:00 UTC-08:00"),
        ("2025-01-15", "11:30 pm Los Angeles to London", "2025-01-16 07:30 UTC"),
        ("2025-01-15", "00:00 Paris in Chicago", "2025-01-14 17:00 UTC-06:00"),
        ("2025-01-15", "9am MT in Sydney", "2025-01-16 03:00 UTC+11:00"),
        ("2025-03-09", "02:30 ET in UTC", nil),
        ("2025-11-02", "01:30 America/New_York in UTC", "2025-11-02 05:30 UTC"),
    ])
    func convertsClocks(day: String, input: String, expected: String?) throws {
        let now = try #require(ISO8601DateFormatter().date(from: day + "T12:00:00Z"))
        let local = try #require(TimeZone(secondsFromGMT: 20700))
        #expect(Calculator.evaluate(input, now: now, localTimeZone: local) == expected)
    }
}
