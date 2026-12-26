import CoreLocation
import Foundation
import PromiseKit

public struct SensorProviderRequest {
    public enum Reason: Equatable {
        case registration
        case trigger(String)
    }

    public var reason: Reason
    public var dependencies: SensorProviderDependencies
    public var location: CLLocation?
    public var serverVersion: Version
    /// The server these values are read for, so a sensor can keep one server's data away from the others.
    public var serverIdentifier: String?

    public init(
        reason: Reason,
        dependencies: SensorProviderDependencies,
        location: CLLocation?,
        serverVersion: Version,
        serverIdentifier: String? = nil
    ) {
        self.reason = reason
        self.dependencies = dependencies
        self.location = location
        self.serverVersion = serverVersion
        self.serverIdentifier = serverIdentifier
    }

    var lastUpdateReason: String {
        switch reason {
        case .registration:
            return "registration"
        case let .trigger(reason):
            return reason
        }
    }
}

public protocol SensorProvider: AnyObject {
    init(request: SensorProviderRequest)
    func sensors() -> Promise<[WebhookSensor]>
}
