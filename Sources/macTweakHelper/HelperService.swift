import BreezeCore
import Darwin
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

    func setRootDaemonBackground(_ background: Bool, withReply reply: @escaping (Int, String?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let (count, error) = RootDaemonThrottler.apply(background: background)
            reply(count, error)
        }
    }
}

/// Strictly allowlisted root-daemon QoS throttler (`taskpolicy -b` / `-B`) used by Battery Guard
/// so Spotlight's `mds_stores` stays off high-power P-cores while on battery without breaking search.
enum RootDaemonThrottler {
    private static let allowlistedNames: Set<String> = ["mds_stores"]

    static func apply(background: Bool) -> (Int, String?) {
        let bufferCount = Int(proc_listallpids(nil, 0))
        guard bufferCount > 0 else { return (0, nil) }

        var pids = [pid_t](repeating: 0, count: bufferCount + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        guard count > 0 else { return (0, nil) }

        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        var affected = 0

        for i in 0..<count {
            let pid = pids[i]
            guard pid > 0 else { continue }

            var bsdInfo = proc_bsdinfo()
            let infoSize = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, Int32(MemoryLayout<proc_bsdinfo>.size))
            guard infoSize == MemoryLayout<proc_bsdinfo>.size, bsdInfo.pbi_uid == 0 else { continue }

            let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
            guard pathLen > 0 else { continue }

            let name = (String(cString: pathBuffer) as NSString).lastPathComponent
            guard allowlistedNames.contains(name) else { continue }

            if runTaskPolicy(background: background, pid: pid) {
                affected += 1
            }
        }
        return (affected, nil)
    }

    private static func runTaskPolicy(background: Bool, pid: pid_t) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/taskpolicy")
        proc.arguments = [background ? "-b" : "-B", "-p", String(pid)]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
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
