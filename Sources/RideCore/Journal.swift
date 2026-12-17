import Foundation

public enum TimingMode: String, Codable, CaseIterable { case fixed, live }

public struct Drive: Codable, Identifiable, Equatable {
    public let id: UUID
    public let road: Road
    public private(set) var duration: TimeInterval
    private var selectedMode: TimingMode?
    private var anchorElapsed: Double?
    private var anchorFraction: Double?
    public var mode: TimingMode { selectedMode ?? .fixed }
    public let departed: Date
    public private(set) var runningSince: Date?
    public private(set) var bankedSeconds: TimeInterval

    public init(road: Road, mode: TimingMode = .fixed, at now: Date) {
        id = UUID(); self.road = road; duration = road.drivingSeconds
        selectedMode = mode; departed = now; runningSince = now; bankedSeconds = 0
    }

    public var deadline: Date? { runningSince?.addingTimeInterval(duration - bankedSeconds) }
    public func elapsed(at now: Date) -> TimeInterval {
        let running = runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return min(duration, bankedSeconds + running)
    }
    public func fraction(at now: Date) -> Double {
        let seconds = anchorElapsed ?? 0, progress = anchorFraction ?? 0
        let part = max(0, elapsed(at: now) - seconds) / (duration - seconds)
        return min(1, progress + part * (1 - progress))
    }
    mutating func adjust(remaining: Double, at now: Date) {
        let elapsed = elapsed(at: now)
        guard mode == .live, runningSince != nil, duration - elapsed > 15,
              remaining.isFinite, remaining > 0 else { return }
        let base = road.drivingSeconds, bound = min(180, base * 0.1)
        let newTotal = max(elapsed + 1, min(base + bound, max(base - bound, elapsed + remaining)))
        guard abs(newTotal - duration) >= 1 else { return }
        anchorFraction = fraction(at: now); anchorElapsed = elapsed; duration = newTotal
    }
    public func remaining(at now: Date) -> Int { Int(ceil(duration - elapsed(at: now))) }
    mutating func togglePause(at now: Date) {
        if runningSince == nil { runningSince = now }
        else { bankedSeconds = elapsed(at: now); runningSince = nil }
    }
}

public struct Arrival: Codable, Identifiable, Equatable {
    public let id: UUID
    public let origin, destination: Place
    public let departed, arrived: Date
    public let meters, focusSeconds: Double
    public var timing: TimingMode?
    public var trail: [GeoPoint]?
}

public struct Journal: Codable, Equatable {
    public private(set) var active: Drive?
    public private(set) var visits: [Arrival] = []
    public private(set) var showingArrival = false
    public private(set) var nextStop: Place?
    // Optional storage lets journals created before saved places decode normally.
    var ambientHistory: [DailyDrive]?
    public internal(set) var expedition: TripJournal?
    private var bookmarks: [Place]?
    public var savedPlaces: [Place] { bookmarks ?? [] }
    public mutating func save(_ places: [Place]) {
        var ids = Set(savedPlaces.map(\.id))
        bookmarks = savedPlaces + places.filter { ids.insert($0.id).inserted }
    }
    public mutating func unsave(_ place: Place) { bookmarks?.removeAll { $0.id == place.id } }
    public mutating func queue(_ place: Place) { nextStop = place }
    public var parkedAt: Place? { visits.last?.destination }
    public init() {}

    public mutating func start(_ road: Road, mode: TimingMode = .fixed, at now: Date) {
        guard active == nil, expedition?.session == nil else { return }
        showingArrival = false; nextStop = nil; active = Drive(road: road, mode: mode, at: now)
    }

    public mutating func adjustETA(remaining: Double, at now: Date) { active?.adjust(remaining: remaining, at: now) }

    /// Reconcile against the saved deadline, including on wake or relaunch.
    @discardableResult public mutating func reconcile(at now: Date) -> Bool {
        guard let drive = active, let deadline = drive.deadline, now >= deadline else { return false }
        let points = drive.road.points
        let count = min(64, points.count)
        let trail = (0..<count).map { points[$0 * (points.count - 1) / (count - 1)] }
        visits.append(Arrival(id: drive.id, origin: drive.road.origin, destination: drive.road.destination,
                              departed: drive.departed, arrived: deadline, meters: drive.road.meters, focusSeconds: drive.duration, timing: drive.mode, trail: trail))
        active = nil; showingArrival = true
        return true
    }

    public mutating func togglePause(at now: Date) {
        guard !reconcile(at: now) else { return }
        active?.togglePause(at: now)
    }
    public mutating func endEarly(at now: Date) {
        guard !reconcile(at: now) else { return }
        active = nil; nextStop = nil
    }
    public mutating func leaveArrival() { showingArrival = false }
}

public struct JournalFile {
    public let url: URL
    public init(url: URL) { self.url = url }
    public func read() throws -> Journal {
        guard FileManager.default.fileExists(atPath: url.path) else { return Journal() }
        return try JSONDecoder().decode(Journal.self, from: Data(contentsOf: url))
    }
    public func write(_ journal: Journal) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(journal).write(to: url, options: .atomic)
    }
}
