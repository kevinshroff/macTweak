import BreezeCore
import Foundation

enum TemperatureUnit: String, Codable, CaseIterable, Identifiable {
    case celsius
    case fahrenheit

    var id: String { rawValue }
    var label: String { self == .celsius ? "°C" : "°F" }
}

enum MenuBarStyle: String, Codable, CaseIterable, Identifiable {
    case temperature
    case temperatureAndFan
    case fan
    case icon

    var id: String { rawValue }

    var label: String {
        switch self {
        case .temperature: return "Temperature"
        case .temperatureAndFan: return "Temperature and fan speed"
        case .fan: return "Fan speed"
        case .icon: return "Icon only"
        }
    }
}

enum MenuBarSensor: String, Codable, CaseIterable, Identifiable {
    case cpu
    case gpu
    case hottest
    case palmRest

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .hottest: return "Hottest core"
        case .palmRest: return "Palm rest"
        }
    }

    func value(in snapshot: ThermalSnapshot) -> Double? {
        switch self {
        case .cpu: return snapshot.cpu
        case .gpu: return snapshot.gpu
        case .hottest: return snapshot.cpuHottest
        case .palmRest: return snapshot.touch
        }
    }
}

/// Everything the user can change. Persisted as JSON in UserDefaults.
struct Settings: Codable, Equatable {
    /// The mode on the power adapter (and on battery, unless `batteryMode` is set).
    var mode: FanMode = .boost
    /// A separate mode to use on battery; nil means the same as plugged in.
    var batteryMode: FanMode?
    var boostStrength: Double = 0.5
    var watchPalmRest = true
    var fixedRPM: Double = 3000
    var unit: TemperatureUnit = .celsius
    var menuBarStyle: MenuBarStyle = .temperature
    var menuBarSensor: MenuBarSensor = .cpu

    private static let key = "settings.v1"

    static func load(from defaults: UserDefaults = .standard) -> Settings {
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(Settings.self, from: data)
        else { return Settings() }
        return settings
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key)
        }
    }

    // Tolerate settings saved by older builds that lack newer fields.
    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Settings()
        mode = (try? container.decode(FanMode.self, forKey: .mode)) ?? defaults.mode
        batteryMode = try? container.decodeIfPresent(FanMode.self, forKey: .batteryMode)
        boostStrength = (try? container.decode(Double.self, forKey: .boostStrength)) ?? defaults.boostStrength
        watchPalmRest = (try? container.decode(Bool.self, forKey: .watchPalmRest)) ?? defaults.watchPalmRest
        fixedRPM = (try? container.decode(Double.self, forKey: .fixedRPM)) ?? defaults.fixedRPM
        unit = (try? container.decode(TemperatureUnit.self, forKey: .unit)) ?? defaults.unit
        menuBarStyle = (try? container.decode(MenuBarStyle.self, forKey: .menuBarStyle)) ?? defaults.menuBarStyle
        menuBarSensor = (try? container.decode(MenuBarSensor.self, forKey: .menuBarSensor)) ?? defaults.menuBarSensor
    }
}
