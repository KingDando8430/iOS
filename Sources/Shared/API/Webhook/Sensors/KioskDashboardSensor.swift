import Combine
import Foundation
import PromiseKit

final class KioskDashboardSensorUpdateSignaler: BaseSensorUpdateSignaler, SensorProviderUpdateSignaler {
    /// Touches arrive continuously, so at most one update per window is sent for them. Set before observing.
    var interactionThrottle: TimeInterval = 60
    private var cancellables = Set<AnyCancellable>()
    private let signal: () -> Void

    init(signal: @escaping () -> Void) {
        self.signal = signal
        super.init(relatedSensorsIds: [
            .kioskDashboard,
        ])
    }

    override func observe() {
        super.observe()
        guard !isObserving else { return }

        let kioskEnabled = Current.kiosk.settingsPublisher
            .map(\.enabled)
            .removeDuplicates()
            .dropFirst()
            .map { _ in () }
        let dashboard = Current.kiosk.displayedDashboardPublisher
            .removeDuplicates()
            .dropFirst()
            .map { _ in () }
        let interaction = Current.kiosk.interactionPublisher
            .throttle(for: .seconds(interactionThrottle), scheduler: DispatchQueue.main, latest: true)

        Publishers.Merge3(kioskEnabled, dashboard, interaction)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.signal()
            }
            .store(in: &cancellables)
        isObserving = true
    }

    override func stopObserving() {
        super.stopObserving()
        guard isObserving else { return }
        cancellables.removeAll()
        isObserving = false
    }
}

/// Reports the path of the dashboard or page the kiosk shows, with the time of the last touch as an
/// attribute. Unavailable outside kiosk mode, and for every server but the one on screen. iOS/iPadOS only.
final class KioskDashboardSensor: AppProcessSensorProvider {
    static let lastInteractionAttribute = "Last Interaction"
    /// Home Assistant rejects longer states.
    private static let maximumStateLength = 255

    private static let dateFormatter = with(ISO8601DateFormatter()) {
        $0.formatOptions = [.withInternetDateTime]
    }

    let request: SensorProviderRequest
    init(request: SensorProviderRequest) {
        self.request = request
    }

    func sensors() -> Promise<[WebhookSensor]> {
        var sensors: [WebhookSensor] = []
        #if os(iOS) && !targetEnvironment(macCatalyst)
        var dashboard = Current.kiosk.displayedDashboard
        if !Current.kioskSettings.enabled || dashboard?.serverIdentifier != request.serverIdentifier {
            dashboard = nil
        }

        let sensor = WebhookSensor(
            name: "Kiosk Dashboard",
            uniqueID: WebhookSensorId.kioskDashboard.rawValue,
            icon: "mdi:view-dashboard",
            state: dashboard.map { String($0.path.prefix(Self.maximumStateLength)) } ?? "unavailable"
        )
        if dashboard != nil, let lastInteraction = Current.kiosk.lastInteraction {
            sensor.Attributes = [
                Self.lastInteractionAttribute: Self.dateFormatter.string(from: lastInteraction),
            ]
        }
        sensors.append(sensor)

        // Set up our observer for navigation and touches
        let _: KioskDashboardSensorUpdateSignaler = request.dependencies.updateSignaler(for: self)
        #endif
        return .value(sensors)
    }
}
