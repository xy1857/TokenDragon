import Foundation
import Testing
@testable import TokenDragon

@Test func growthThresholds() {
    #expect(Growth(0).level == 1)
    #expect(Growth(180_000_000).level == 101)
    #expect(Growth(5_000_000_000).name == "星翼龙")
    #expect(Growth(Int64.max).level == 1000)
    for (i, level) in Growth.levels.enumerated() {
        let xp = Growth.threshold(level)
        #expect(Growth(xp).stage == i)
        #expect(Growth(xp).level == level)
        if level > 1 {
            #expect(Growth(xp - 1).stage == i - 1)
            #expect(Growth(xp - 1).next == 1)
        }
    }
    let report = UsageReport(desktop: 110, cli: 79, historical: 101, estimated: 6)
    #expect(report.experience == 138)
}

@Test func usageCalendar() {
    let monday = ISO8601DateFormatter().date(from: "2025-04-06T16:00:00Z")!
    let rows = ["2025-03-31", "2025-04-06", "2025-04-07"].map {
        DailyUsage(day: $0, desktop: .init(total: 5), cli: .init(total: 7))
    }
    let s = UsageReport(days: rows).summary(at: monday)
    #expect(s.today.total == 12)
    #expect(s.week.total == 12)
    #expect(s.month.total == 24)
    #expect(s.all.total == 36)
    #expect(s.last30.count == 30)
    #expect(s.last30.last?.day == "2025-04-07")
    #expect(DragonClock.countdown(86401) == "1天 00:00:01")
}

@Test func alertsSurviveSleepAndRestart() throws {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }
    func snap(_ t: Double, _ left: Int, _ deadline: Double) -> LimitSnapshot {
        .init(observedAt: at(t), fiveHour: nil, weekly: .init(remaining: left, resetsAt: at(deadline)), isLive: true)
    }
    var journal = QuotaJournal()
    #expect(journal.receive(snap(0, 18, 3600), now: start).map(\.kind) == [.low])
    #expect(journal.tick(now: at(1800)).map(\.kind) == [.rest])
    journal = try JSONDecoder().decode(QuotaJournal.self, from: JSONEncoder().encode(journal))
    #expect(journal.tick(now: at(1801)).isEmpty)
    #expect(journal.tick(now: at(3000)).map(\.kind) == [.charge])
    #expect(journal.tick(now: at(3600)).isEmpty)
    #expect(journal.latest?.remaining(at: at(3601)) == nil)
    #expect(journal.receive(snap(0, 100, 3600), now: at(3602)).isEmpty)
    #expect(journal.receive(snap(3603, 100, 9999), now: at(3603)).map(\.kind) == [.full])
    #expect(journal.receive(snap(3604, 100, 9999), now: at(3604)).isEmpty)
    #expect(journal.receive(snap(9500, 0, 9999), now: at(9500)).map(\.kind) == [.charge])
    #expect(journal.tick(now: at(9501)).isEmpty)
    #expect(journal.receive(snap(10000, 97, 20000), now: at(10000)).isEmpty)
}

@Test func separateWindowDeadlinesAndRestoration() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let short = now.addingTimeInterval(250)
    let long = now.addingTimeInterval(25 * 60)
    var journal = QuotaJournal()
    var snapshot = LimitSnapshot(observedAt: now,
        fiveHour: .init(remaining: 5, resetsAt: short), weekly: .init(remaining: 60, resetsAt: long), isLive: false)
    let alerts = journal.receive(snapshot, now: now)
    #expect(alerts == [Reminder(window: .fiveHour, kind: .charge), Reminder(window: .weekly, kind: .rest)])
    #expect(journal.currentState(now: now) == .charge)
    #expect(journal.latest?.remaining(at: now) == 5)
    #expect(journal.latest?.remaining(at: short) == 60)
    #expect(journal.tick(now: short).isEmpty)
    snapshot.observedAt = short.addingTimeInterval(1)
    snapshot.fiveHour = .init(remaining: 100, resetsAt: nil)
    #expect(journal.receive(snapshot, now: snapshot.observedAt) == [Reminder(window: .fiveHour, kind: .full)])
    #expect(journal.tick(now: long.addingTimeInterval(-600)) == [Reminder(window: .weekly, kind: .charge)])
    #expect(journal.tick(now: long.addingTimeInterval(1)).isEmpty)
}
