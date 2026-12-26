import Foundation

/// What the web frontend currently shows, as reported by the view controller hosting it.
public struct KioskDisplayedDashboard: Equatable {
    /// The path only, such as `/lovelace/0`: no host, query or fragment.
    public let path: String
    public let serverIdentifier: String
    /// The reporting frontend, so one that goes away only takes back its own report.
    public let owner: ObjectIdentifier

    public init(path: String, serverIdentifier: String, owner: ObjectIdentifier) {
        self.path = path
        self.serverIdentifier = serverIdentifier
        self.owner = owner
    }
}
