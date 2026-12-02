import BreezeCore
import Foundation

enum HelperReply: Equatable, Sendable {
    case success
    case failure(String)
    case unreachable
}

struct HelperIdentity: Equatable, Sendable {
    let build: Int
    let protocolVersion: Int
}

/// Talks to the privileged helper over XPC. Every call has a timeout, so a missing
/// or stuck helper can never hang the app.
final class HelperClient: @unchecked Sendable {
    static let shared = HelperClient()

    private let lock = NSLock()
    private var connection: NSXPCConnection?

    // MARK: Calls

    func hello(timeout: TimeInterval = 2, completion: @escaping (HelperIdentity?) -> Void) {
        call(timeout: timeout, fallback: nil, completion: completion) { helper, finish in
            helper.hello { build, protocolVersion in
                finish(HelperIdentity(build: build, protocolVersion: protocolVersion))
            }
        }
    }

    func setTargets(_ rpms: [Double], completion: @escaping (HelperReply) -> Void) {
        call(timeout: 3, fallback: .unreachable, completion: completion) { helper, finish in
            helper.setFanTargets(rpms.map { NSNumber(value: $0) }) { error in
                finish(error.map(HelperReply.failure) ?? .success)
            }
        }
    }

    func setAutomatic(timeout: TimeInterval = 3, completion: @escaping (HelperReply) -> Void) {
        call(timeout: timeout, fallback: .unreachable, completion: completion) { helper, finish in
            helper.setAutomatic { error in finish(error.map(HelperReply.failure) ?? .success) }
        }
    }

    func status(completion: @escaping (String?) -> Void) {
        call(timeout: 3, fallback: nil, completion: completion) { helper, finish in
            helper.status { finish($0) }
        }
    }

    func updateHelper(fromPath path: String, completion: @escaping (HelperReply) -> Void) {
        call(timeout: 10, fallback: .unreachable, completion: completion) { helper, finish in
            helper.updateHelper(atPath: path) { error in finish(error.map(HelperReply.failure) ?? .success) }
        }
    }

    func setRootDaemonBackground(_ background: Bool,
                                 timeout: TimeInterval = 3,
                                 completion: @escaping (Int, HelperReply) -> Void) {
        call(timeout: timeout, fallback: (0, HelperReply.unreachable), completion: { result in
            completion(result.0, result.1)
        }) { helper, finish in
            helper.setRootDaemonBackground(background) { count, error in
                finish((count, error.map(HelperReply.failure) ?? .success))
            }
        }
    }

    /// Drops the connection; the next call opens a fresh one.
    func reset() {
        lock.lock()
        let old = connection
        connection = nil
        lock.unlock()
        old?.invalidate()
    }

    // MARK: Async and blocking forms

    func hello() async -> HelperIdentity? {
        await withCheckedContinuation { continuation in hello { continuation.resume(returning: $0) } }
    }

    func updateHelper(fromPath path: String) async -> HelperReply {
        await withCheckedContinuation { continuation in updateHelper(fromPath: path) { continuation.resume(returning: $0) } }
    }

    /// Waits for a reply. Only for the command line and app termination; never call from an XPC reply.
    func blocking<T>(_ body: (@escaping (T) -> Void) -> Void) -> T {
        let semaphore = DispatchSemaphore(value: 0)
        let box = Box<T>()
        body { value in
            box.value = value
            semaphore.signal()
        }
        semaphore.wait()
        return box.value!
    }

    // MARK: Private

    private func call<T>(timeout: TimeInterval,
                         fallback: T,
                         completion: @escaping (T) -> Void,
                         body: (BreezeHelperProtocol, @escaping (T) -> Void) -> Void) {
        let once = OnceFlag()
        let finish: (T) -> Void = { value in
            if once.claim() { completion(value) }
        }
        let proxy = currentConnection().remoteObjectProxyWithErrorHandler { _ in finish(fallback) }
        guard let helper = proxy as? BreezeHelperProtocol else {
            finish(fallback)
            return
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) { finish(fallback) }
        body(helper, finish)
    }

    private func currentConnection() -> NSXPCConnection {
        lock.lock()
        defer { lock.unlock() }
        if let connection {
            return connection
        }
        let connection = NSXPCConnection(machServiceName: BreezeConstants.helperLabel, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: BreezeHelperProtocol.self)
        // Only talk to a helper signed by the same team as this app.
        if let team = CodeSigning.currentTeamIdentifier() {
            connection.setCodeSigningRequirement(CodeSigning.requirement(identifier: BreezeConstants.helperLabel, team: team))
        }
        connection.invalidationHandler = { [weak self, weak connection] in
            guard let self else { return }
            self.lock.lock()
            if self.connection === connection { self.connection = nil }
            self.lock.unlock()
        }
        connection.resume()
        self.connection = connection
        return connection
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}

private final class Box<T>: @unchecked Sendable {
    var value: T?
}
