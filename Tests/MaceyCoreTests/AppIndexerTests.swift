import Foundation
import MaceyCore
import Testing

struct AppIndexerTests {
    let base: URL

    init() throws {
        base = FileManager.default.temporaryDirectory
            .appendingPathComponent("MaceyIndexerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    private func makeDirectory(_ relative: String) throws -> URL {
        let url = base.appendingPathComponent(relative, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func paths(_ entries: [AppEntry]) -> [String] {
        entries.map(\.url.path)
    }

    @Test func findsAppsTwoLevelsDeepWithoutDescendingIntoBundles() throws {
        let root = try makeDirectory("root")
        _ = try makeDirectory("root/Alpha.app/Contents/Inner.app")
        _ = try makeDirectory("root/Utilities/Beta.app")
        _ = try makeDirectory("root/Deep/Deeper/Gamma.app")
        _ = try makeDirectory("root/Upper.APP")
        FileManager.default.createFile(atPath: root.appendingPathComponent("notes.txt").path, contents: Data())
        FileManager.default.createFile(atPath: root.appendingPathComponent("Fake.app").path, contents: Data())

        let entries = AppIndexer(roots: [root]).scan()

        #expect(entries.map(\.name) == ["Alpha", "Beta", "Upper"])
        #expect(paths(entries).contains(root.appendingPathComponent("Alpha.app").path))
        #expect(paths(entries).contains(root.appendingPathComponent("Utilities/Beta.app").path))
    }

    @Test func indexesSymlinkedBundleUnderSymlinkPath() throws {
        let outside = try makeDirectory("outside")
        let real = try makeDirectory("outside/Real.app")
        let root = try makeDirectory("root")
        let link = root.appendingPathComponent("X.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        _ = outside

        let entries = AppIndexer(roots: [root]).scan()

        #expect(entries.count == 1)
        #expect(entries.first?.name == "X")
        #expect(entries.first?.url.path == link.path)
    }

    @Test func rootThatIsAnAppIsIndexed() throws {
        let solo = try makeDirectory("Core/Solo.app")

        let entries = AppIndexer(roots: [solo]).scan()

        #expect(entries.count == 1)
        #expect(entries.first?.name == "Solo")
        #expect(entries.first?.url.path == solo.path)
    }

    @Test func bundleReachableByTwoPathsAppearsOnce() throws {
        let first = try makeDirectory("first")
        let real = try makeDirectory("first/Shared.app")
        let second = try makeDirectory("second")
        try FileManager.default.createSymbolicLink(
            at: second.appendingPathComponent("Shared.app"),
            withDestinationURL: real
        )

        let entries = AppIndexer(roots: [first, second, real]).scan()

        #expect(entries.count == 1)
        #expect(entries.first?.url.path == real.path)
    }

    @Test func missingRootsAreSkippedAndResultsSortedByName() throws {
        let root = try makeDirectory("root")
        _ = try makeDirectory("root/zeta.app")
        _ = try makeDirectory("root/Alpha.app")
        _ = try makeDirectory("root/beta.app")
        let missing = base.appendingPathComponent("does-not-exist", isDirectory: true)

        let entries = AppIndexer(roots: [missing, root]).scan()

        #expect(entries.map(\.name) == ["Alpha", "beta", "zeta"])
    }
}
