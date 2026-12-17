import Foundation

/// Dayflow's day rolls over at 04:00 local time. Store the window chosen at
/// departure so a time-zone change cannot move an existing ride to another day.
public struct WorkDay: Codable, Equatable {
    public let start, end: Date
    public let key: String

    public init(containing date: Date, calendar: Calendar = .current) {
        let today = calendar.date(bySettingHour: 4, minute: 0, second: 0, of: date)!
        start = date < today ? calendar.date(byAdding: .day, value: -1, to: today)! : today
        end = calendar.date(byAdding: .day, value: 1, to: start)!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        key = formatter.string(from: start)
    }
}

public struct WorkBlock: Decodable {
    public let start, end: Date
    public let category: String
    public init(start: Date, end: Date, category: String) {
        self.start = start
        self.end = end
        self.category = category
    }
}

/// An Ambient drive has its own position. It never moves a manually parked car.
public struct DailyDrive: Identifiable, Codable, Equatable {
    public let id: UUID
    public let day: WorkDay
    public let routeID: String
    public let destination: Place
    public let startPosition, goalPosition: Double
    public let categories: Set<String>
    public let countingFrom: Date
    public fileprivate(set) var workSeconds = 0.0
    public fileprivate(set) var closedAt: Date?
    // Older journals contain only a Dayflow total. Leave that total alone until
    // the user opts into local activity tracking for the rest of this drive.
    public fileprivate(set) var livePaused: Bool?
    public var isLive: Bool { livePaused != nil }
    public var position: Double { min(goalPosition, startPosition + workSeconds) }
    public var arrived: Bool { position >= goalPosition }
    public var fraction: Double { (position - startPosition) / (goalPosition - startPosition) }
}

extension Journal {
    public var dailyDrives: [DailyDrive] { ambientHistory ?? [] }
    public var currentDaily: DailyDrive? {
        guard let last = dailyDrives.last, last.closedAt == nil else { return nil }
        return last
    }
    public func dailyStart(on route: USRoadTrip) -> Double {
        let position = dailyDrives.last(where: { $0.routeID == route.info.id })?.position ?? 0
        return position >= route.road.drivingSeconds ? 0 : position
    }
    public mutating func setDailyDestination(on route: USRoadTrip, stop: USRoadTrip.Stop,
                                             categories: Set<String>, includeEarlier: Bool, at date: Date) {
        let day = WorkDay(containing: date)
        let start = dailyStart(on: route)
        guard (!includeEarlier || !categories.isEmpty), currentDaily == nil, stop.seconds > start,
              route.info.mode != .endurance,
              route.stops.contains(where: { $0.seconds == stop.seconds && $0.place.id == stop.place.id }) else { return }
        let since = max(includeEarlier ? day.start : date, dailyDrives.last?.closedAt ?? .distantPast)
        let drive = DailyDrive(id: UUID(), day: day, routeID: route.info.id, destination: stop.place,
                               startPosition: start, goalPosition: stop.seconds, categories: categories, countingFrom: since)
        if ambientHistory == nil { ambientHistory = [] }
        ambientHistory?.append(drive)
    }

    /// An optional Dayflow snapshot is applied exactly once, before the first
    /// live sample. A late card can never move a live car forward or backward.
    public mutating func startLiveDaily(on route: USRoadTrip, stop: USRoadTrip.Stop,
                                        categories: Set<String> = [], blocks: [WorkBlock] = [], at date: Date) {
        guard currentDaily == nil else { return }
        setDailyDestination(on: route, stop: stop, categories: categories,
                            includeEarlier: !categories.isEmpty, at: date)
        guard let drive = currentDaily else { return }
        if !categories.isEmpty { syncDaily(id: drive.id, blocks: blocks, at: date) }
        setLivePaused(false, id: drive.id)
    }

    public mutating func setLivePaused(_ paused: Bool, id: UUID) {
        guard currentDaily?.id == id, let index = ambientHistory?.indices.last else { return }
        ambientHistory?[index].livePaused = paused
    }

    public var manualRideActive: Bool { active != nil || expedition?.session != nil }
    public mutating func endDaily(at date: Date) {
        guard let drive = currentDaily, let index = ambientHistory?.indices.last else { return }
        ambientHistory?[index].closedAt = min(drive.day.end, max(drive.countingFrom, date))
    }

    /// Recalculate from the full timeline, including corrections. Union overlapping
    /// cards and subtract manual sessions before granting a second of road time.
    public mutating func syncDaily(id: UUID, blocks: [WorkBlock], at date: Date) {
        guard let drive = currentDaily, drive.id == id, !drive.isLive,
              let index = ambientHistory?.indices.last else { return }
        let limit = min(drive.day.end, date)
        var reserved = visits.map { ($0.departed, $0.arrived) }
        reserved += (expedition?.entries ?? []).map { ($0.started, $0.parked) }
        if let active { reserved.append((active.departed, min(active.deadline ?? limit, limit))) }
        if let session = expedition?.session { reserved.append((session.started, limit)) }

        var edges: [Date: (work: Int, reserved: Int)] = [:]
        func mark(_ start: Date, _ end: Date, manual: Bool) {
            let a = max(start, drive.countingFrom), b = min(end, limit)
            guard a < b else { return }
            if manual {
                edges[a, default: (0, 0)].reserved += 1
                edges[b, default: (0, 0)].reserved -= 1
            } else {
                edges[a, default: (0, 0)].work += 1
                edges[b, default: (0, 0)].work -= 1
            }
        }
        for block in blocks where drive.categories.contains(block.category) { mark(block.start, block.end, manual: false) }
        for (a,b) in reserved { mark(a, b, manual: true) }
        var work = 0, manual = 0, seconds = 0.0
        var previous = drive.countingFrom
        for (time, delta) in edges.sorted(by: { $0.key < $1.key }) {
            if work > 0 && manual == 0 { seconds += time.timeIntervalSince(previous) }
            work += delta.work
            manual += delta.reserved
            previous = time
        }
        ambientHistory?[index].workSeconds = seconds
        if date >= drive.day.end { endDaily(at: drive.day.end) }
    }
}

public enum AmbientStatus: Equatable {
    case off, awaitingConsent, running, paused, idle, excludedApp, manualRide, away
}

/// The sample anchor exists only while the process is observing activity.
/// Never infer work across sleep, a suspended app, a restart or a clock change.
public struct AmbientClock {
    public static let idleLimit: TimeInterval = 300
    private var anchor: (id: UUID, date: Date)?
    public init() {}

    public mutating func sample(_ journal: inout Journal, at date: Date,
                                idleSeconds: Double, excluded: Bool, away: Bool = false) -> AmbientStatus {
        let previous = anchor
        anchor = nil
        guard let drive = journal.currentDaily, let index = journal.ambientHistory?.indices.last else { return .off }
        let state: AmbientStatus
        if !drive.isLive { state = .awaitingConsent }
        else if drive.livePaused == true { state = .paused }
        else if journal.manualRideActive { state = .manualRide }
        else if away || !idleSeconds.isFinite || idleSeconds < 0 { state = .away }
        else if idleSeconds >= Self.idleLimit { state = .idle }
        else if excluded { state = .excludedApp }
        else { state = .running }

        if state == .running, date >= drive.countingFrom {
            if let previous, previous.id == drive.id,
               date.timeIntervalSince(previous.date) <= 3 {
                let elapsed = min(date, drive.day.end).timeIntervalSince(previous.date)
                if elapsed > 0 { journal.ambientHistory?[index].workSeconds += elapsed }
            }
            if date < drive.day.end { anchor = (drive.id, date) }
        }
        if date >= drive.day.end {
            journal.endDaily(at: drive.day.end)
            return .off
        }
        return state
    }
}

public struct DistractionCheck {
    private var app: String?
    private var since: Date?
    public init() {}

    public mutating func shouldRemind(frontmost: String?, watched: Set<String>, at date: Date) -> Bool {
        guard let frontmost, watched.contains(frontmost) else {
            app = nil
            since = nil
            return false
        }
        if frontmost != app {
            app = frontmost
            since = date
        }
        return since.map { date.timeIntervalSince($0) >= 15 } ?? false
    }
}
