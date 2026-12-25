import Foundation

enum UnitConversion {
    private enum Dimension { case length, mass, duration, temperature }

    private struct Unit {
        let dimension: Dimension
        let symbol: String
        let factor: Double
        let offset: Double
        let aliases: [String]

        init(_ dimension: Dimension, _ symbol: String, _ factor: Double, _ aliases: [String], offset: Double = 0) {
            self.dimension = dimension
            self.symbol = symbol
            self.factor = factor
            self.aliases = aliases
            self.offset = offset
        }
    }

    private static let units: [Unit] = [
        Unit(.length, "mm", 0.001, ["millimeter", "millimeters", "millimetre", "millimetres"]),
        Unit(.length, "cm", 0.01, ["centimeter", "centimeters", "centimetre", "centimetres"]),
        Unit(.length, "m", 1, ["meter", "meters", "metre", "metres"]),
        Unit(.length, "km", 1000, ["kilometer", "kilometers", "kilometre", "kilometres"]),
        Unit(.length, "in", 0.0254, ["inch", "inches"]),
        Unit(.length, "ft", 0.3048, ["foot", "feet"]),
        Unit(.length, "yd", 0.9144, ["yard", "yards"]),
        Unit(.length, "mi", 1609.344, ["mile", "miles"]),
        Unit(.mass, "g", 0.001, ["gram", "grams"]),
        Unit(.mass, "kg", 1, ["kilogram", "kilograms"]),
        Unit(.mass, "oz", 0.45359237 / 16, ["ounce", "ounces"]),
        Unit(.mass, "lb", 0.45359237, ["lbs", "pound", "pounds"]),
        Unit(.duration, "s", 1, ["sec", "secs", "second", "seconds"]),
        Unit(.duration, "min", 60, ["mins", "minute", "minutes"]),
        Unit(.duration, "h", 3600, ["hr", "hrs", "hour", "hours"]),
        Unit(.duration, "d", 86400, ["day", "days"]),
        Unit(.temperature, "°C", 1, ["c", "celsius"]),
        Unit(.temperature, "°F", 5 / 9, ["f", "fahrenheit"], offset: 32),
        Unit(.temperature, "K", 1, ["kelvin", "kelvins"], offset: 273.15),
    ]

    private static func unit(_ name: Substring) -> Unit? {
        let key = name.lowercased()
        return units.first { $0.symbol.lowercased() == key || $0.aliases.contains(key) }
    }

    static func evaluate(_ input: String) -> String? {
        let pattern = /([+-]?[0-9]*\.?[0-9]+|[+-]?[0-9]+\.)\s*([°a-zA-Z]+)\s+(?i:in|to)\s+([°a-zA-Z]+)/
        guard let match = input.wholeMatch(of: pattern),
              let amount = Double(match.1), amount.isFinite,
              let source = unit(match.2), let destination = unit(match.3),
              source.dimension == destination.dimension else { return nil }
        let base = (amount - source.offset) * source.factor
        let result = base / destination.factor + destination.offset
        guard result.isFinite else { return nil }
        return Calculator.format(result) + " " + destination.symbol
    }
}
