import Foundation

public enum SensorGroup: String, CaseIterable, Sendable {
    case cpuPerformance
    case cpuEfficiency
    case gpu
    case memory
    case storage
    case battery
    case palmRest
    case wireless
    case airflow
    case other

    public var title: String {
        switch self {
        case .cpuPerformance: return "CPU performance cores"
        case .cpuEfficiency: return "CPU efficiency cores"
        case .gpu: return "GPU"
        case .memory: return "Memory"
        case .storage: return "SSD"
        case .battery: return "Battery"
        case .palmRest: return "Palm rest"
        case .wireless: return "Wi-Fi"
        case .airflow: return "Airflow"
        case .other: return "Other"
        }
    }

    public var isCPU: Bool { self == .cpuPerformance || self == .cpuEfficiency }
}

public struct SensorDescriptor: Hashable, Sendable {
    public let key: String
    public let name: String
    public let group: SensorGroup

    public init(key: String, name: String, group: SensorGroup) {
        self.key = key
        self.name = name
        self.group = group
    }
}

public enum ChipFamily: String, Sendable {
    case m1, m2, m3, m4, unknown
}

public struct ChipInfo: Sendable {
    public let name: String
    public let family: ChipFamily

    /// Reads the marketing name ("Apple M1 Max") and derives the family from it.
    public static func current() -> ChipInfo {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0)
        let name = String(cString: buffer)
        return ChipInfo(name: name, family: family(forBrand: name))
    }

    public static func family(forBrand brand: String) -> ChipFamily {
        let tokens = brand.split(separator: " ")
        if tokens.contains("M1") { return .m1 }
        if tokens.contains("M2") { return .m2 }
        if tokens.contains("M3") { return .m3 }
        if tokens.contains("M4") { return .m4 }
        return .unknown
    }
}

/// Which SMC keys mean what on each Apple Silicon generation.
public enum SensorCatalog {
    public static func descriptors(for family: ChipFamily) -> [SensorDescriptor] {
        chipSensors(for: family) + commonSensors
    }

    /// Prefixes used to find CPU and GPU sensors on chips this catalog doesn't know yet.
    public static let fallbackPrefixes: [(prefix: String, group: SensorGroup)] = [
        ("Tp", .cpuPerformance),
        ("Te", .cpuEfficiency),
        ("Tg", .gpu),
    ]

    private static func chipSensors(for family: ChipFamily) -> [SensorDescriptor] {
        let (performance, efficiency, gpu): ([String], [String], [String])
        switch family {
        case .m1:
            performance = ["Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b"]
            efficiency = ["Tp09", "Tp0T"]
            gpu = ["Tg05", "Tg0D", "Tg0L", "Tg0T"]
        case .m2:
            performance = ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"]
            efficiency = ["Tp1h", "Tp1t", "Tp1p", "Tp1l"]
            gpu = ["Tg0f", "Tg0j"]
        case .m3:
            performance = ["Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E", "Tf44", "Tf49", "Tf4A", "Tf4B", "Tf4D", "Tf4E"]
            efficiency = ["Te05", "Te0L", "Te0P", "Te0S"]
            gpu = ["Tf14", "Tf18", "Tf19", "Tf1A", "Tf24", "Tf28", "Tf29", "Tf2A"]
        case .m4:
            performance = ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0V", "Tp0Y", "Tp0b", "Tp0e"]
            efficiency = ["Te05", "Te0S", "Te09", "Te0H"]
            gpu = ["Tg0G", "Tg0H", "Tg1U", "Tg1k", "Tg0K", "Tg0L", "Tg0d", "Tg0e", "Tg0j", "Tg0k"]
        case .unknown:
            return []
        }
        return numbered(performance, "Performance core", .cpuPerformance)
            + numbered(efficiency, "Efficiency core", .cpuEfficiency)
            + numbered(gpu, "GPU cluster", .gpu)
    }

    private static let commonSensors: [SensorDescriptor] = [
        SensorDescriptor(key: "Ts0P", name: "Palm rest", group: .palmRest),
        SensorDescriptor(key: "Ts1P", name: "Palm rest 2", group: .palmRest),
        SensorDescriptor(key: "TB0T", name: "Battery", group: .battery),
        SensorDescriptor(key: "TB1T", name: "Battery cell 1", group: .battery),
        SensorDescriptor(key: "TB2T", name: "Battery cell 2", group: .battery),
        SensorDescriptor(key: "TH0x", name: "SSD", group: .storage),
        SensorDescriptor(key: "TH0a", name: "SSD 2", group: .storage),
        SensorDescriptor(key: "TH0b", name: "SSD 3", group: .storage),
        SensorDescriptor(key: "TW0P", name: "Wi-Fi module", group: .wireless),
        SensorDescriptor(key: "TaLP", name: "Airflow left", group: .airflow),
        SensorDescriptor(key: "TaRF", name: "Airflow right", group: .airflow),
    ] + numbered(["Tm00", "Tm01", "Tm02", "Tm04", "Tm05", "Tm06", "Tm08", "Tm09", "Tm0A"], "Memory", .memory)

    private static func numbered(_ keys: [String], _ name: String, _ group: SensorGroup) -> [SensorDescriptor] {
        keys.enumerated().map { SensorDescriptor(key: $1, name: "\(name) \($0 + 1)", group: group) }
    }
}
