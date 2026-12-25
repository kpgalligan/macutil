import Foundation
import MaceyCore
import Observation

/// The tiling options for window layouts, kept in `UserDefaults`. Both are off by default.
@MainActor
@Observable
public final class WindowSettings {
    public static let gapKey = "windows.gap", cycleSizesKey = "windows.cycleSizes"

    @ObservationIgnored private let defaults: UserDefaults
    private var storedGap: Int
    private var storedCyclesSizes: Bool

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        storedGap = WindowTiling(gap: defaults.integer(forKey: Self.gapKey)).gap
        storedCyclesSizes = defaults.bool(forKey: Self.cycleSizesKey)
    }

    /// Points, clamped to 0...`WindowTiling.maxGap`.
    public var gap: Int {
        get { storedGap }
        set {
            storedGap = WindowTiling(gap: newValue).gap
            defaults.set(storedGap, forKey: Self.gapKey)
        }
    }

    public var cyclesSizes: Bool {
        get { storedCyclesSizes }
        set {
            storedCyclesSizes = newValue
            defaults.set(newValue, forKey: Self.cycleSizesKey)
        }
    }

    public var tiling: WindowTiling {
        WindowTiling(gap: gap, cyclesSizes: cyclesSizes)
    }
}
