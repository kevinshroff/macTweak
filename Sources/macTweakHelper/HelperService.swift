import BreezeCore
import Foundation
import os

/// Accepts XPC connections, but only from the Breeze app signed by the same team as this helper.
final class HelperListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let controller: FanController
    private let clientRequirement: String
    private let lock = NSLock()
    private var nextClientID: UInt64 = 0

    init(controller: FanController) {
        self.controller = controller
        clientRequirement = CodeSigning.requirement(
            identifier: BreezeConstants.appBundleIdentifier,
            team: CodeSigning.currentTeamIdentifier()
        )
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        lock.lock()
        nextClientID += 1
        let clientID = nextClientID
        lock.unlock()

        // Messages from processes that don't satisfy the requirement invalidate the connection.
        connection.setCodeSigningRequirement(clientRequirement)
        connection.exportedInterface = NSXPCInterface(with: BreezeHelperProtocol.self)
        connection.exportedObject = HelperSession(controller: controller, clientID: clientID)
        connection.invalidationHandler = { [controller] in controller.clientDisconnected(clientID) }
        connection.interruptionHandler = { [controller] in controller.clientDisconnected(clientID) }
        connection.resume()
        return true
    }
}

final class HelperSession: NSObject, BreezeHelperProtocol {
    private let controller: FanController
    private let clientID: UInt64

    init(controller: FanController, clientID: UInt64) {
        self.controller = controller
        self.clientID = clientID
    }

    func hello(withReply reply: @escaping (Int, Int) -> Void) {
        reply(BreezeConstants.helperBuild, BreezeConstants.helperProtocolVersion)
    }

    func setFanTargets(_ rpms: [NSNumber], withReply reply: @escaping (String?) -> Void) {
        reply(controller.setTargets(rpms.map(\.doubleValue), client: clientID))
    }

    func setAutomatic(withReply reply: @escaping (String?) -> Void) {
        controller.restoreAutomatic(reason: "requested by app")
        reply(nil)
    }

    func status(withReply reply: @escaping (String) -> Void) {
        reply(controller.statusJSON())
    }

    func updateHelper(atPath path: String, withReply reply: @escaping (String?) -> Void) {
        if let error = HelperUpdater.install(from: path) {
            reply(error)
            return
        }
        reply(nil)
        // Give the reply time to leave, then exit; launchd starts the new binary on the next request.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [controller] in
            controller.restoreAutomatic(reason: "helper updated")
            exit(EXIT_SUCCESS)
        }
    }
}

/// Lets the app update the helper without another password prompt, as long as the
/// new binary is signed by the same team as the running helper.
enum HelperUpdater {
    static func install(from sourcePath: String) -> String? {
        guard let team = CodeSigning.currentTeamIdentifier() else {
            return "This helper is not team-signed, so it can only be updated by reinstalling it."
        }
        let requirement = CodeSigning.requirement(identifier: BreezeConstants.helperLabel, team: team)
        let destination = BreezeConstants.helperInstallPath
        let staging = destination + ".new"
        let fileManager = FileManager.default

        guard let attributes = try? fileManager.attributesOfItem(atPath: sourcePath),
              attributes[.type] as? FileAttributeType == .typeRegular
        else {
            return "No helper binary at \(sourcePath)"
        }

        do {
            try? fileManager.removeItem(atPath: staging)
            try fileManager.copyItem(atPath: sourcePath, toPath: staging)
            // Validate the copy, which lives in a root-only directory, so it can't be swapped afterwards.
            guard CodeSigning.validate(path: staging, requirement: requirement) else {
                try? fileManager.removeItem(atPath: staging)
                return "The new helper is not signed by team \(team)."
            }
            guard chown(staging, 0, 0) == 0, chmod(staging, 0o755) == 0 else {
                try? fileManager.removeItem(atPath: staging)
                return "Could not set helper permissions (errno \(errno))."
            }
            // rename() swaps in a new inode, so the kernel's signature cache never sees a modified file.
            guard rename(staging, destination) == 0 else {
                try? fileManager.removeItem(atPath: staging)
                return "Could not replace the helper (errno \(errno))."
            }
        } catch {
            try? fileManager.removeItem(atPath: staging)
            return "Could not copy the new helper: \(error.localizedDescription)"
        }
        Logger(subsystem: BreezeConstants.loggingSubsystem, category: "helper")
            .info("Helper replaced from \(sourcePath, privacy: .public)")
        return nil
    }
}
