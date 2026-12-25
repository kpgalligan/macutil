import CoreGraphics
import Foundation
import MaceyCore

/// The open windows and displays at one moment.
public struct WindowSnapshot {
    public let windows: [OpenWindow]
    public let displays: [WindowDisplay]
    /// Current frames; empty unless read for a restore.
    public let frames: [WindowHandle: CGRect]
}

public struct LayoutRestoreOutcome: Hashable, Sendable {
    public let moved: Int
    public let failed: Int
    public let missing: [SavedWindow]

    public var isComplete: Bool { moved > 0 && failed == 0 && missing.isEmpty }
}

/// Records where the open windows are and moves them back. Never launches, closes, raises or focuses anything.
/// Needs Accessibility trust, which callers check first.
@MainActor
public final class WindowArranger {
    private let listing: any WindowListing
    private let access: any WindowAccessing

    public init(listing: any WindowListing, access: any WindowAccessing) {
        self.listing = listing
        self.access = access
    }

    /// Reads no frames.
    public func snapshot() -> WindowSnapshot {
        WindowSnapshot(windows: listing.openWindows(), displays: access.displays(), frames: [:])
    }

    /// Makes no system calls.
    public func plan(_ layout: SavedLayout, in snapshot: WindowSnapshot) -> SavedLayoutPlan {
        layout.plan(
            candidates: snapshot.windows.map { window in
                WindowCandidate(
                    bundleID: window.bundleID,
                    appName: window.appName,
                    title: window.title,
                    isMinimized: window.isMinimized,
                    frame: snapshot.frames[window.handle]
                )
            },
            displays: snapshot.displays
        )
    }

    /// The open windows that are not minimized.
    public func capture() -> [SavedWindow] {
        let snapshot = self.snapshot()
        let windows = snapshot.windows.filter { !$0.isMinimized }
        let frames = readFrames(of: windows)
        return windows.compactMap { window in
            guard let frame = frames[window.handle],
                  let display = WindowGeometry.displayIndex(of: frame, in: snapshot.displays)
            else { return nil }
            return SavedWindow(
                bundleID: window.bundleID,
                appName: window.appName,
                title: window.title,
                frame: frame,
                display: snapshot.displays[display]
            )
        }
    }

    public func restore(_ layout: SavedLayout) -> LayoutRestoreOutcome {
        let listed = snapshot()
        let apps = Set(layout.windows.map(\.appKey))
        let fresh = WindowSnapshot(
            windows: listed.windows,
            displays: listed.displays,
            frames: readFrames(of: listed.windows.filter { apps.contains($0.bundleID ?? $0.appName) })
        )
        let plan = self.plan(layout, in: fresh)

        var moved = 0
        var unresponsive: Set<Int32> = []
        for move in plan.moves {
            let window = fresh.windows[move.candidate].handle
            guard !unresponsive.contains(window.pid) else { continue }
            if access.setFrame(move.frame, of: window) {
                moved += 1
                continue
            }
            let result = access.frame(of: window)
            if result == move.frame {
                moved += 1
            } else if result == nil {
                unresponsive.insert(window.pid)
            }
        }
        return LayoutRestoreOutcome(moved: moved, failed: plan.moves.count - moved, missing: plan.missing)
    }

    /// Stops reading an app's windows at the first one that does not answer.
    private func readFrames(of windows: [OpenWindow]) -> [WindowHandle: CGRect] {
        var frames: [WindowHandle: CGRect] = [:]
        var unresponsive: Set<Int32> = []
        for window in windows where !unresponsive.contains(window.handle.pid) {
            if let frame = access.frame(of: window.handle) {
                frames[window.handle] = frame
            } else {
                unresponsive.insert(window.handle.pid)
            }
        }
        return frames
    }
}
