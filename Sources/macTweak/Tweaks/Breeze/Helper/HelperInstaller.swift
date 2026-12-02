import BreezeCore
import Foundation

/// Installs and removes the privileged helper using the standard macOS administrator prompt.
enum HelperInstaller {
    enum Failure: Error, Equatable {
        case cancelled
        case missingFiles
        case failed(String)

        var message: String {
            switch self {
            case .cancelled: return "Installation was cancelled."
            case .missingFiles: return "Breeze's helper files are missing from the app bundle. Try reinstalling Breeze."
            case .failed(let detail): return detail
            }
        }
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: BreezeConstants.helperPlistPath)
            && FileManager.default.fileExists(atPath: BreezeConstants.helperInstallPath)
    }

    /// The helper binary shipped inside the app bundle.
    static var embeddedHelperPath: String {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/LaunchServices/\(BreezeConstants.helperLabel)")
            .path
    }

    /// Asks for an administrator password and installs (or reinstalls) the helper.
    /// Blocks while the password prompt is up; call on the main thread.
    static func install() -> Result<Void, Failure> {
        guard let script = resource("install-helper.sh"),
              let plist = resource("\(BreezeConstants.helperLabel).plist"),
              FileManager.default.fileExists(atPath: embeddedHelperPath)
        else { return .failure(.missingFiles) }
        return runAsAdministrator(
            [script, embeddedHelperPath, plist],
            prompt: "Breeze needs to install a small helper so it can control your fans."
        )
    }

    static func uninstall() -> Result<Void, Failure> {
        guard let script = resource("uninstall-helper.sh") else { return .failure(.missingFiles) }
        return runAsAdministrator([script], prompt: "Breeze needs your permission to remove its fan helper.")
    }

    // MARK: Private

    private static func resource(_ name: String) -> String? {
        Bundle.main.path(forResource: name, ofType: nil)
    }

    private static func runAsAdministrator(_ arguments: [String], prompt: String) -> Result<Void, Failure> {
        let command = (["/bin/sh"] + arguments).map(shellQuoted).joined(separator: " ")
        let source = "do shell script \(appleScriptQuoted(command)) with prompt \(appleScriptQuoted(prompt)) with administrator privileges"
        guard let script = NSAppleScript(source: source) else {
            return .failure(.failed("Could not prepare the installer."))
        }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        guard let error else { return .success(()) }
        if error[NSAppleScript.errorNumber] as? Int == -128 {
            return .failure(.cancelled)
        }
        return .failure(.failed(error[NSAppleScript.errorMessage] as? String ?? "The helper could not be installed."))
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptQuoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
