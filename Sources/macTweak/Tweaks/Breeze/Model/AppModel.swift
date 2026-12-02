import AppKit
import BreezeCore
import Observation
import os
import ServiceManagement

enum HelperState: Equatable {
    case checking
    case notInstalled
    case installing
    case updating
    case ready
    case unreachable
    case failed(String)
}

/// A one-line explanation of what the fans are doing and why.
struct StatusSummary: Equatable {
    enum Tone { case neutral, active, warning, danger }
    let title: String
    let tone: Tone
}

/// The app's single source of truth: live readings, settings, helper state, and the control loop.
@MainActor
@Observable
final class AppModel {
    private(set) var snapshot = ThermalSnapshot()
    private(set) var history = History(capacity: 300)
    private(set) var allSensors: [SensorReading] = []
    private(set) var helperState: HelperState = .checking
    private(set) var helperError: String?
    private(set) var driver: BoostDriver = .system
    /// What Breeze is asking the fans to do; nil while macOS is in control.
    private(set) var requestedTargets: [Double]?
    /// The smoothed chip temperature Boost acts on.
    private(set) var smoothedChip: Double?
    private(set) var launchAtLogin = false
    private(set) var onBattery = false

    let chipName: String
    let sensorsAvailable: Bool

    var settings: Settings {
        didSet { settingsDidChange(from: oldValue) }
    }

    /// Set while a view listing every sensor is visible, so polling reads them all.
    var showsAllSensors = false {
        didSet { updatePollSchedule() }
    }

    /// Set while the thermal dashboard or popover is visible for 1 Hz live updates.
    var isUIVisible = false {
        didSet { updatePollSchedule() }
    }

    private(set) var isStarted = false
    @ObservationIgnored private var currentPollInterval: TimeInterval = 0

    @ObservationIgnored var onUpdate: (() -> Void)?
    @ObservationIgnored private var policy = FanPolicy()
    @ObservationIgnored private let reader: SensorReader?
    @ObservationIgnored private let client = HelperClient.shared
    @ObservationIgnored private let readQueue = DispatchQueue(label: "com.kevinshroff.Breeze.sensors", qos: .utility)
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var holdsManualControl = false
    @ObservationIgnored private var requestInFlight = false
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private var tickCount = 0
    @ObservationIgnored private var isRefreshingHelper = false
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private let log = Logger(subsystem: BreezeConstants.loggingSubsystem, category: "app")
    @ObservationIgnored private let power = PowerSourceMonitor()
    /// Sample models used for screenshots never persist settings or talk to the helper.
    @ObservationIgnored private let isPreview: Bool

    init(reader: SensorReader? = try? SensorReader(), settings: Settings = .load(), isPreview: Bool = false) {
        self.reader = reader
        self.settings = settings
        self.isPreview = isPreview
        chipName = reader?.chip.name ?? "Unknown chip"
        sensorsAvailable = reader != nil
        onBattery = power.onBattery
        applySettingsToPolicy()
    }

    /// The mode in effect right now, which depends on the power source when a battery mode is set.
    var activeMode: FanMode {
        (onBattery ? settings.batteryMode : nil) ?? settings.mode
    }

    /// Whether the Mac has a battery at all, so power-source settings only appear on laptops.
    var hasBattery: Bool { power.hasBattery }

    var fans: [FanState] { snapshot.fans }
    var hasFans: Bool { !snapshot.fans.isEmpty || (reader?.fanCount ?? 0) > 0 }
    var canControlFans: Bool { helperState == .ready }

    // MARK: Lifecycle

    func start() {
        guard !isStarted else { return }
        isStarted = true
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Monitoring temperatures and controlling fan speed"
        )
        launchAtLogin = SMAppService.mainApp.status == .enabled
        power.onChange = { [weak self] onBattery in
            self?.powerSourceChanged(onBattery: onBattery)
        }
        power.start()
        poll()
        updatePollSchedule()

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        }

        Task { await refreshHelper() }
    }

    /// Hands the fans back to macOS before the app exits or the module stops.
    func shutdown() {
        guard isStarted else { return }
        isStarted = false
        timer?.invalidate()
        timer = nil
        currentPollInterval = 0
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
        if holdsManualControl {
            _ = client.blocking { client.setAutomatic(timeout: 1.5, completion: $0) }
            holdsManualControl = false
        }
        client.reset()
    }

    /// Power-saving adaptive polling: 1s when driving fans or UI is visible, 3s when idle in Auto mode.
    private func updatePollSchedule() {
        guard isStarted else { return }
        let desiredInterval: TimeInterval = (activeMode != .automatic || isUIVisible || showsAllSensors) ? 1.0 : 3.0
        guard desiredInterval != currentPollInterval else { return }
        currentPollInterval = desiredInterval
        timer?.invalidate()
        let t = Timer(timeInterval: desiredInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        t.tolerance = desiredInterval == 1.0 ? 0.2 : 1.0
        RunLoop.main.add(t, forMode: .common)
        self.timer = t
    }

    // MARK: Settings

    /// Picks the mode for the power source in use: on battery with a separate battery mode,
    /// that's what changes; otherwise the plugged-in mode does.
    func setMode(_ mode: FanMode) {
        if onBattery, settings.batteryMode != nil {
            settings.batteryMode = mode
        } else {
            settings.mode = mode
        }
    }

    private func powerSourceChanged(onBattery: Bool) {
        let before = activeMode
        self.onBattery = onBattery
        log.info("Now on \(onBattery ? "battery" : "power adapter", privacy: .public); mode \(self.activeMode.rawValue, privacy: .public)")
        applySettingsToPolicy()
        if activeMode != before {
            control(snapshot)
        }
        onUpdate?()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            log.error("Launch at login change failed: \(error.localizedDescription, privacy: .public)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func settingsDidChange(from old: Settings) {
        guard !isPreview else {
            applySettingsToPolicy()
            return
        }
        settings.save()
        applySettingsToPolicy()
        if settings.mode != old.mode || settings.batteryMode != old.batteryMode || settings.fixedRPM != old.fixedRPM {
            // React right away instead of waiting for the next poll.
            control(snapshot)
        }
        onUpdate?()
    }

    private func applySettingsToPolicy() {
        policy.mode = activeMode
        policy.boost = BoostCurve(strength: settings.boostStrength)
        policy.watchPalmRest = settings.watchPalmRest
        policy.fixedRPM = settings.fixedRPM
        updatePollSchedule()
    }

    // MARK: Helper

    func refreshHelper() async {
        guard !isRefreshingHelper else { return }
        isRefreshingHelper = true
        defer { isRefreshingHelper = false }
        guard HelperInstaller.isInstalled else {
            helperState = .notInstalled
            return
        }
        guard let identity = await client.hello() else {
            helperState = .unreachable
            return
        }
        if identity.build == BreezeConstants.helperBuild, identity.protocolVersion == BreezeConstants.helperProtocolVersion {
            helperState = .ready
            consecutiveFailures = 0
            return
        }

        // The installed helper is from another build: swap in the one inside this app.
        helperState = .updating
        log.info("Updating helper from build \(identity.build, privacy: .public) to \(BreezeConstants.helperBuild, privacy: .public)")
        let reply = await client.updateHelper(fromPath: HelperInstaller.embeddedHelperPath)
        guard reply == .success else {
            helperState = .failed("The fan helper couldn't update itself. Reinstall it to keep controlling the fans.")
            return
        }
        try? await Task.sleep(for: .seconds(1))
        client.reset()
        if let updated = await client.hello(), updated.build == BreezeConstants.helperBuild {
            helperState = .ready
        } else {
            helperState = .failed("The fan helper didn't come back after updating. Reinstall it to continue.")
        }
    }

    func installHelper() {
        helperState = .installing
        // Let the "installing" state render before the password prompt blocks the main thread.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            let result = HelperInstaller.install()
            Task { @MainActor in
                switch result {
                case .success:
                    self.client.reset()
                    try? await Task.sleep(for: .milliseconds(500))
                    await self.refreshHelper()
                case .failure(.cancelled):
                    await self.refreshHelper()
                case .failure(let failure):
                    self.helperState = .failed(failure.message)
                }
            }
        }
    }

    func uninstallHelper() {
        if holdsManualControl {
            _ = client.blocking { client.setAutomatic(timeout: 1.5, completion: $0) }
            holdsManualControl = false
        }
        client.reset()
        switch HelperInstaller.uninstall() {
        case .success:
            helperState = .notInstalled
        case .failure(.cancelled):
            break
        case .failure(let failure):
            helperState = .failed(failure.message)
        }
    }

    // MARK: Polling and control

    private func poll() {
        guard let reader else { return }
        let includeAll = showsAllSensors
        readQueue.async {
            let snapshot = reader.read(includeAllSensors: includeAll)
            Task { @MainActor [weak self] in self?.ingest(snapshot) }
        }
    }

    private func ingest(_ snapshot: ThermalSnapshot) {
        self.snapshot = snapshot
        if !snapshot.sensors.isEmpty {
            allSensors = snapshot.sensors
        }
        tickCount += 1
        if tickCount % 2 == 1 {
            history.append(snapshot)
        }
        control(snapshot)
        retryHelperIfNeeded()
        onUpdate?()
    }

    /// Keeps checking on a missing or unresponsive helper, so control resumes on its own once it's back.
    private func retryHelperIfNeeded() {
        switch helperState {
        case .unreachable, .notInstalled:
            guard tickCount % 10 == 0 else { return }
        case .failed:
            guard tickCount % 60 == 0 else { return }
        default:
            return
        }
        Task { await refreshHelper() }
    }

    private func control(_ snapshot: ThermalSnapshot) {
        guard !snapshot.fans.isEmpty, !isPreview else { return }
        let command = policy.command(for: snapshot)
        driver = policy.driver
        smoothedChip = policy.smoothedChip

        switch command {
        case .automatic:
            requestedTargets = nil
            if holdsManualControl, canControlFans {
                holdsManualControl = false
                client.setAutomatic { _ in }
            }
        case .manual(let targets):
            // Only show targets the helper can actually apply.
            requestedTargets = canControlFans ? targets : nil
            guard canControlFans, !requestInFlight else { return }
            requestInFlight = true
            holdsManualControl = true
            client.setTargets(targets) { reply in
                Task { @MainActor [weak self] in self?.handle(reply) }
            }
        }
    }

    private func handle(_ reply: HelperReply) {
        requestInFlight = false
        switch reply {
        case .success:
            consecutiveFailures = 0
            helperError = nil
        case .failure(let message):
            helperError = message
        case .unreachable:
            consecutiveFailures += 1
            if consecutiveFailures >= 3 {
                consecutiveFailures = 0
                client.reset()
                Task { await refreshHelper() }
            }
        }
    }

    private func didWake() {
        // The SMC may have reset fan modes while asleep; start the curve fresh and re-assert.
        policy.reset()
        applySettingsToPolicy()
        poll()
    }

    /// Puts the model into a fixed state for rendering screenshots, without touching the hardware.
    func loadPreview(snapshot: ThermalSnapshot, history: History, requested: [Double]?,
                     driver: BoostDriver, smoothedChip: Double?, helperState: HelperState) {
        self.snapshot = snapshot
        self.history = history
        self.allSensors = snapshot.sensors
        self.requestedTargets = requested
        self.driver = driver
        self.smoothedChip = smoothedChip
        self.helperState = helperState
    }

    // MARK: Derived state for the UI

    /// True when the helper's overheat protection has fans at full speed despite a lower request.
    var safetyOverride: Bool {
        guard let requestedTargets else { return false }
        return zip(snapshot.fans, requestedTargets).contains { fan, requested in
            fan.isManual && requested < fan.maximum - 50 && fan.target >= fan.maximum - 1
        }
    }

    var status: StatusSummary {
        if !sensorsAvailable {
            return StatusSummary(title: "Sensors unavailable", tone: .danger)
        }
        if !hasFans {
            return StatusSummary(title: "No fans on this Mac", tone: .neutral)
        }
        switch helperState {
        case .notInstalled where activeMode != .automatic:
            return StatusSummary(title: "Setup needed", tone: .warning)
        case .unreachable, .failed:
            if activeMode != .automatic {
                return StatusSummary(title: "Helper not responding", tone: .danger)
            }
        case .installing, .updating:
            return StatusSummary(title: "Setting up…", tone: .neutral)
        default:
            break
        }
        if safetyOverride {
            return StatusSummary(title: "Overheat protection", tone: .danger)
        }
        switch activeMode {
        case .automatic:
            return StatusSummary(title: "macOS in control", tone: .neutral)
        case .boost:
            switch driver {
            case .system: return StatusSummary(title: "Boost · standing by", tone: .neutral)
            case .chip: return StatusSummary(title: "Boost · cooling the chip", tone: .active)
            case .palmRest: return StatusSummary(title: "Boost · cooling the palm rest", tone: .active)
            }
        case .fixed:
            return StatusSummary(title: "Fixed speed", tone: .active)
        case .max:
            return StatusSummary(title: "Full speed", tone: .active)
        }
    }
}
