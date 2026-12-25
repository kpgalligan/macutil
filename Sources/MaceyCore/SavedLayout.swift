import CoreGraphics
import Foundation

/// One window as recorded in a saved layout.
public struct SavedWindow: Codable, Hashable, Sendable {
    public let bundleID: String?
    public let appName: String
    /// May be empty.
    public let title: String
    /// In Accessibility coordinates.
    public let frame: CGRect
    /// The display holding the window when it was saved.
    public let display: WindowDisplay

    public init(bundleID: String?, appName: String, title: String, frame: CGRect, display: WindowDisplay) {
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.frame = frame
        self.display = display
    }

    /// Identifies the app; windows pair only within the same key.
    public var appKey: String { bundleID ?? appName }
}

/// Where a set of windows was when the user saved it.
public struct SavedLayout: Codable, Hashable, Identifiable, Sendable {
    public static let maxNameLength = 64
    public static let maxWindows = 200

    public let id: UUID
    public var name: String
    public var windows: [SavedWindow]
    public var savedAt: Date

    /// Unique, in first-appearance order.
    public var appNames: [String] { SavedLayoutPlan.uniqueAppNames(windows) }
}

/// Every saved layout, sorted by name. Names are unique without regard to case.
public struct SavedLayoutLibrary: Codable, Hashable, Sendable {
    public static let currentVersion = 1
    public static let maxLayouts = 100

    public private(set) var version: Int
    public private(set) var layouts: [SavedLayout]

    public init() {
        version = Self.currentVersion
        layouts = []
    }

    /// Whether a decoded library follows every rule the mutating methods keep.
    public var isValid: Bool {
        guard version == Self.currentVersion,
              layouts.count <= Self.maxLayouts,
              Set(layouts.map(\.id)).count == layouts.count
        else { return false }
        for (index, layout) in layouts.enumerated() {
            guard Self.normalizedName(layout.name) == layout.name,
                  !layouts[..<index].contains(where: { Self.sameName($0.name, layout.name) }),
                  (1...SavedLayout.maxWindows).contains(layout.windows.count),
                  layout.windows.allSatisfy(Self.hasArea)
            else { return false }
        }
        return true
    }

    /// Trimmed; nil when empty, longer than `maxNameLength` or containing a control character or newline.
    public static func normalizedName(_ text: String) -> String? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= SavedLayout.maxNameLength,
              !name.unicodeScalars.contains(where: {
                  $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0)
              })
        else { return nil }
        return name
    }

    /// Ignores case.
    public func layout(named name: String) -> SavedLayout? {
        layouts.first { Self.sameName($0.name, name) }
    }

    /// The layouts whose name matches, best first; ties and a blank query keep the order of `layouts`.
    public func matches(query: String) -> [SavedLayout] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return layouts }
        return layouts.enumerated().compactMap { offset, layout -> (offset: Int, layout: SavedLayout, score: Int)? in
            FuzzyMatcher.score(query: query, candidate: layout.name).map { (offset, layout, $0) }
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.offset < $1.offset }
        .map(\.layout)
    }

    /// Keeps the first `maxWindows` windows. nil when the name is invalid or taken, `windows` is empty or the
    /// library holds `maxLayouts`.
    public mutating func add(
        name: String, windows: [SavedWindow], at date: Date, id: UUID = UUID()
    ) -> SavedLayout? {
        let windows = Self.storable(windows)
        guard let name = Self.normalizedName(name), layout(named: name) == nil,
              !windows.isEmpty, layouts.count < Self.maxLayouts
        else { return nil }
        let layout = SavedLayout(id: id, name: name, windows: windows, savedAt: date)
        layouts.append(layout)
        sort()
        return layout
    }

    /// False when the id is unknown or `windows` is empty.
    public mutating func replaceWindows(id: UUID, windows: [SavedWindow], at date: Date) -> Bool {
        let windows = Self.storable(windows)
        guard !windows.isEmpty, let index = layouts.firstIndex(where: { $0.id == id }) else { return false }
        layouts[index].windows = windows
        layouts[index].savedAt = date
        sort()
        return true
    }

    public mutating func remove(id: UUID) -> SavedLayout? {
        guard let index = layouts.firstIndex(where: { $0.id == id }) else { return nil }
        return layouts.remove(at: index)
    }

    private mutating func sort() {
        layouts.sort { $0.name.caseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Drops windows without an area, which would make the saved file invalid.
    private static func storable(_ windows: [SavedWindow]) -> [SavedWindow] {
        Array(windows.filter(hasArea).prefix(SavedLayout.maxWindows))
    }

    private static func hasArea(_ window: SavedWindow) -> Bool {
        window.frame.size.width > 0 && window.frame.size.height > 0
    }

    private static func sameName(_ a: String, _ b: String) -> Bool {
        a.caseInsensitiveCompare(b) == .orderedSame
    }
}

/// An open window, identified by its index in the caller's array.
public struct WindowCandidate: Hashable, Sendable {
    public let bundleID: String?
    public let appName: String
    public let title: String
    public let isMinimized: Bool
    /// Where the window is now; nil when not read.
    public let frame: CGRect?

    public init(bundleID: String?, appName: String, title: String, isMinimized: Bool, frame: CGRect? = nil) {
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.isMinimized = isMinimized
        self.frame = frame
    }
}

/// Which open window goes where to restore a layout.
public struct SavedLayoutPlan: Hashable, Sendable {
    public struct Move: Hashable, Sendable {
        /// Index of the open window.
        public let candidate: Int
        public let frame: CGRect
    }

    /// In saved-window order; each candidate at most once.
    public let moves: [Move]
    /// Saved windows with no open counterpart, in saved order.
    public let missing: [SavedWindow]

    /// Unique, in first-appearance order.
    public var missingAppNames: [String] { Self.uniqueAppNames(missing) }

    fileprivate static func uniqueAppNames(_ windows: [SavedWindow]) -> [String] {
        var seen: Set<String> = []
        return windows.map(\.appName).filter { seen.insert($0).inserted }
    }
}

extension SavedLayout {
    /// Pairs saved windows with open windows of the same app: by title and where they already are together, then by
    /// title, then by where they already are, then in order. Without displays every window is missing.
    public func plan(candidates: [WindowCandidate], displays: [WindowDisplay]) -> SavedLayoutPlan {
        let targets = windows.compactMap {
            WindowGeometry.restoredFrame($0.frame, savedOn: $0.display, displays: displays)
        }
        guard targets.count == windows.count else { return SavedLayoutPlan(moves: [], missing: windows) }

        var pairs: [Int?] = Array(repeating: nil, count: windows.count)
        var claimed: Set<Int> = []

        /// Gives each unpaired saved window the candidate `pick` chooses among its app's unclaimed ones.
        func pass(_ pick: (_ saved: Int, _ open: [Int]) -> Int?) {
            for saved in windows.indices where pairs[saved] == nil {
                let open = candidates.indices.filter {
                    !claimed.contains($0)
                        && (candidates[$0].bundleID ?? candidates[$0].appName) == windows[saved].appKey
                }
                guard let choice = pick(saved, open) else { continue }
                pairs[saved] = choice
                claimed.insert(choice)
            }
        }

        func sameTitle(_ saved: Int, _ open: [Int]) -> [Int] {
            let title = windows[saved].title
            return title.isEmpty ? [] : open.filter { candidates[$0].title == title }
        }

        /// The window already at the target. Only the origin has to match: an app can refuse the exact size.
        func inPlace(_ saved: Int, _ open: [Int]) -> Int? {
            let target = targets[saved]
            var best: (index: Int, difference: CGFloat)?
            for index in open {
                guard let frame = candidates[index].frame,
                      abs(frame.minX - target.minX) <= 1, abs(frame.minY - target.minY) <= 1
                else { continue }
                let difference = abs(frame.width - target.width) + abs(frame.height - target.height)
                if best.map({ difference < $0.difference }) ?? true {
                    best = (index, difference)
                }
            }
            return best?.index
        }

        // Before the title alone, so windows sharing a title are not swapped when their order has changed.
        pass { saved, open in inPlace(saved, sameTitle(saved, open)) }
        pass { saved, open in sameTitle(saved, open).first }
        pass(inPlace)
        pass { _, open in
            open.first { !candidates[$0].isMinimized } ?? open.first
        }

        return SavedLayoutPlan(
            moves: windows.indices.compactMap { saved in
                pairs[saved].map { SavedLayoutPlan.Move(candidate: $0, frame: targets[saved]) }
            },
            missing: windows.indices.filter { pairs[$0] == nil }.map { windows[$0] }
        )
    }
}
