import Foundation

public enum BreezeConstants {
    public static let appBundleIdentifier = "com.kevinshroff.macTweak"
    public static let helperLabel = "com.kevinshroff.macTweak.Helper"
    public static let helperInstallPath = "/Library/PrivilegedHelperTools/com.kevinshroff.macTweak.Helper"
    public static let helperPlistPath = "/Library/LaunchDaemons/com.kevinshroff.macTweak.Helper.plist"
    public static let loggingSubsystem = "com.kevinshroff.macTweak"

    /// Bump whenever the helper's code changes; the app updates an older helper automatically.
    public static let helperBuild = 4
    /// Bump only when the XPC interface changes incompatibly.
    public static let helperProtocolVersion = 1

    /// Manual fan control lapses back to macOS unless the app renews it within this window.
    public static let leaseDuration: TimeInterval = 15

    /// The helper forces full speed when the hottest chip sensor stays at or above this temperature…
    public static let failsafeEngageCelsius = 100.0
    /// …for this many consecutive seconds (single-sensor spikes don't count)…
    public static let failsafeConfirmSeconds = 3
    /// …holds full speed for at least this long…
    public static let failsafeMinimumSeconds: TimeInterval = 30
    /// …and hands back to the requested speed once it has cooled to this.
    public static let failsafeReleaseCelsius = 90.0
}
