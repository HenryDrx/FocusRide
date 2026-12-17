import Foundation
import RideCore

/// Only public, read-only Dayflow commands. Titles, app lists, and descriptions
/// are ignored by the decoder and never enter the FocusRide journal.
enum DayflowReader {
    private struct CategoryList: Decodable {
        struct Category: Decodable {
            let name: String
            let is_idle: Bool
        }
        let categories: [Category]
    }
    private struct Timeline: Decodable {
        let date: String
        let cards: [WorkBlock]
    }

    static func categories() async throws -> [String] {
        let data = try await run(["categories"])
        let list = try JSONDecoder().decode(CategoryList.self, from: data)
        return list.categories.filter { !$0.is_idle }.map(\.name).sorted()
    }

    static func timeline(day: String) async throws -> [WorkBlock] {
        let data = try await run(["timeline", day])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let timeline = try decoder.decode(Timeline.self, from: data)
        guard timeline.date == day else { throw CocoaError(.fileReadCorruptFile) }
        return timeline.cards
    }

    private static func run(_ arguments: [String]) async throws -> Data {
        try await Task.detached(priority: .utility) {
            let paths = ["/Applications/Dayflow.app/Contents/Helpers/dayflow", "/usr/local/bin/dayflow"]
            guard let path = paths.first(where: FileManager.default.isExecutableFile(atPath:)) else {
                throw CocoaError(.fileNoSuchFile)
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments + ["--json"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            try process.run()
            let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 12, execute: timeout)
            defer { timeout.cancel() }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
            return data
        }.value
    }
}
