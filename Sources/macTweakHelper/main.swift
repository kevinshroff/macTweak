import BreezeCore
import Foundation
import os

// Breeze's privileged helper. launchd starts it on demand when the app connects to its
// Mach service; it performs the SMC writes that need root and nothing else.

let log = Logger(subsystem: BreezeConstants.loggingSubsystem, category: "helper")

let controller: FanController
do {
    controller = try FanController()
} catch {
    log.fault("Cannot open the SMC: \(String(describing: error), privacy: .public)")
    exit(EXIT_FAILURE)
}

// Start clean: undo any manual mode left behind by a previous run that died.
controller.restoreAutomatic(reason: "helper started", force: true)
controller.start()

let listenerDelegate = HelperListenerDelegate(controller: controller)
let listener = NSXPCListener(machServiceName: BreezeConstants.helperLabel)
listener.delegate = listenerDelegate
listener.resume()

// launchd sends SIGTERM on unload, logout and shutdown: give the fans back first.
let signalSources: [DispatchSourceSignal] = [SIGTERM, SIGINT, SIGHUP].map { signalNumber in
    signal(signalNumber, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
    source.setEventHandler {
        controller.restoreAutomatic(reason: "signal \(signalNumber)")
        exit(EXIT_SUCCESS)
    }
    source.resume()
    return source
}

log.info("Breeze helper build \(BreezeConstants.helperBuild, privacy: .public) ready")
withExtendedLifetime((listener, listenerDelegate, signalSources)) {
    dispatchMain()
}
