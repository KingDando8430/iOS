import Foundation
import GRDB
@testable import Shared
import SharedTesting
import Testing

@Suite(.isolatedEnvironment)
struct KioskDashboardSensorTests {
    private final class Signals: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        func signal() {
            lock.lock()
            count += 1
            lock.unlock()
        }

        var value: Int {
            lock.lock()
            defer { lock.unlock() }
            return count
        }
    }

    private final class Owner {}

    private let owner = Owner()

    private func makeKiosk(enabled: Bool = true) throws -> KioskModeManager {
        let database = try DatabaseQueue()
        try database.createSchemaWithPrivateDefaults()
        try database.write { db in
            try KioskSettings(enabled: enabled).insert(db, onConflict: .replace)
        }
        Current.database = { database }
        let kiosk = KioskModeManager()
        Current.kiosk = kiosk
        return kiosk
    }

    private func dashboard(path: String = "/lovelace/0") -> KioskDisplayedDashboard {
        .init(path: path, serverIdentifier: "server-1", owner: ObjectIdentifier(owner))
    }

    private func sensor(server: String = "server-1") throws -> WebhookSensor {
        let provider = KioskDashboardSensor(request: .init(
            reason: .trigger("test"),
            dependencies: .init(),
            location: nil,
            serverVersion: .init(),
            serverIdentifier: server
        ))
        return try #require(provider.sensors().value?.first)
    }

    @Test func reportsThePathAndTheLastTouch() throws {
        let kiosk = try makeKiosk()
        Current.date = { Date(timeIntervalSince1970: 0) }
        kiosk.setDisplayedDashboard(dashboard())
        kiosk.recordInteraction()

        let reported = try sensor()

        #expect(reported.State as? String == "/lovelace/0")
        #expect(
            reported
                .Attributes?[KioskDashboardSensor.lastInteractionAttribute] as? String == "1970-01-01T00:00:00Z"
        )
    }

    @Test func anotherServerLearnsNothing() throws {
        let kiosk = try makeKiosk()
        kiosk.setDisplayedDashboard(dashboard())
        kiosk.recordInteraction()

        let reported = try sensor(server: "server-2")

        #expect(reported.State as? String == "unavailable")
        #expect(reported.Attributes == nil)
    }

    @Test func unavailableOutsideKioskMode() throws {
        let kiosk = try makeKiosk(enabled: false)
        kiosk.setDisplayedDashboard(dashboard())

        let state = try sensor().State as? String
        #expect(state == "unavailable")
    }

    @Test func longPathsAreCutToWhatHomeAssistantAccepts() throws {
        let kiosk = try makeKiosk()
        kiosk.setDisplayedDashboard(dashboard(path: "/" + String(repeating: "a", count: 300)))

        let state = try sensor().State as? String
        #expect(state?.count == 255)
    }

    @Test func onlyTheReportingFrontendClearsItsDashboard() throws {
        let kiosk = try makeKiosk()
        kiosk.setDisplayedDashboard(dashboard())

        kiosk.clearDisplayedDashboard(reportedBy: ObjectIdentifier(Owner.self))
        #expect(kiosk.displayedDashboard == dashboard())

        kiosk.clearDisplayedDashboard(reportedBy: ObjectIdentifier(owner))
        #expect(kiosk.displayedDashboard == nil)
    }

    @Test func navigationSignalsOnlyWhileObserving() async throws {
        let kiosk = try makeKiosk()
        let signals = Signals()
        let signaler = KioskDashboardSensorUpdateSignaler(signal: signals.signal)
        signaler.observe()
        signaler.observe()

        kiosk.setDisplayedDashboard(dashboard())
        let deadline = Date().addingTimeInterval(30)
        while signals.value == 0, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(signals.value == 1)

        signaler.stopObserving()
        signaler.stopObserving()
        kiosk.setDisplayedDashboard(dashboard(path: "/config"))
        #expect(signals.value == 1)
        #expect(!signaler.isObserving)
    }

    @Test func touchesSignalThroughTheThrottle() async throws {
        let kiosk = try makeKiosk()
        let signals = Signals()
        let signaler = KioskDashboardSensorUpdateSignaler(signal: signals.signal)
        signaler.interactionThrottle = 0.1
        signaler.observe()

        kiosk.recordInteraction()
        let deadline = Date().addingTimeInterval(30)
        while signals.value == 0, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(signals.value >= 1)
        signaler.stopObserving()
    }
}
