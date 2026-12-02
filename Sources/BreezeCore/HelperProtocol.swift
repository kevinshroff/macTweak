import Foundation

/// The XPC interface the privileged helper exports to the app.
@objc(BreezeHelperProtocol)
public protocol BreezeHelperProtocol {
    /// Reports the helper's build number and protocol version.
    func hello(withReply reply: @escaping (_ build: Int, _ protocolVersion: Int) -> Void)

    /// Puts fans under manual control. One entry per fan, in RPM; a negative entry leaves that fan automatic.
    /// Each call renews the control lease; without renewal the helper hands control back to macOS.
    func setFanTargets(_ rpms: [NSNumber], withReply reply: @escaping (_ error: String?) -> Void)

    /// Hands every fan back to macOS.
    func setAutomatic(withReply reply: @escaping (_ error: String?) -> Void)

    /// Diagnostic state as a JSON object.
    func status(withReply reply: @escaping (_ json: String) -> Void)

    /// Replaces the installed helper with the binary at `path` if it is signed by the same team,
    /// then exits so launchd starts the new version on the next request.
    func updateHelper(atPath path: String, withReply reply: @escaping (_ error: String?) -> Void)

    /// Demotes (`background == true`) or restores (`background == false`) allowlisted root-owned
    /// Sequoia background daemons (currently `mds_stores`) via `/usr/sbin/taskpolicy`.
    /// Returns the number of affected PIDs and an optional error message.
    func setRootDaemonBackground(_ background: Bool, withReply reply: @escaping (_ count: Int, _ error: String?) -> Void)
}
