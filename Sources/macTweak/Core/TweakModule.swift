import Foundation

/// Protocol for any modular macOS tweak managed by macTweak.
/// Add future tweaks by conforming to this protocol and registering them in `TweakManager`.
@MainActor
protocol TweakModule: AnyObject {
    var id: String { get }
    var name: String { get }
    var summary: String { get }
    var isRunning: Bool { get }

    func start()
    func stop()
}
