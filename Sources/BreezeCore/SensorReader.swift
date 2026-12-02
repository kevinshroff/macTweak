import Foundation

public struct FanState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let name: String
    public var actual: Double
    public var target: Double
    public let minimum: Double
    public let maximum: Double
    /// Raw SMC mode: 0 automatic, 1 manual; Apple Silicon also reports 3 while the system has the fan stopped.
    public var mode: Int

    public init(id: Int, name: String, actual: Double, target: Double, minimum: Double, maximum: Double, mode: Int) {
        self.id = id
        self.name = name
        self.actual = actual
        self.target = target
        self.minimum = minimum
        self.maximum = maximum
        self.mode = mode
    }

    public var isManual: Bool { mode == 1 }
    public var isSpinning: Bool { actual > 100 }
    /// Actual speed as a fraction of this fan's maximum.
    public var fraction: Double { maximum > 0 ? min(max(actual / maximum, 0), 1) : 0 }
}

public struct SensorReading: Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let name: String
    public let group: SensorGroup
    public let celsius: Double

    public init(key: String, name: String, group: SensorGroup, celsius: Double) {
        self.key = key
        self.name = name
        self.group = group
        self.celsius = celsius
    }
}

/// One poll of every temperature and fan the app cares about. Temperatures are °C.
public struct ThermalSnapshot: Equatable, Sendable {
    public var timestamp: Date
    public var cpu: Double?
    public var cpuHottest: Double?
    public var gpu: Double?
    public var palmRest: Double?
    public var battery: Double?
    public var ssd: Double?
    public var memory: Double?
    public var wifi: Double?
    public var fans: [FanState]
    /// Every sensor, filled only when requested.
    public var sensors: [SensorReading]

    public init(timestamp: Date = Date(), cpu: Double? = nil, cpuHottest: Double? = nil, gpu: Double? = nil,
                palmRest: Double? = nil, battery: Double? = nil, ssd: Double? = nil, memory: Double? = nil,
                wifi: Double? = nil, fans: [FanState] = [], sensors: [SensorReading] = []) {
        self.timestamp = timestamp
        self.cpu = cpu
        self.cpuHottest = cpuHottest
        self.gpu = gpu
        self.palmRest = palmRest
        self.battery = battery
        self.ssd = ssd
        self.memory = memory
        self.wifi = wifi
        self.fans = fans
        self.sensors = sensors
    }

    /// The temperature that best represents how hard the chip is working.
    public var chip: Double? {
        switch (cpu, gpu) {
        case let (cpu?, gpu?): return max(cpu, gpu)
        case let (cpu?, nil): return cpu
        case let (nil, gpu?): return gpu
        default: return nil
        }
    }

    /// The temperature closest to what your hands feel: palm rest, else battery (which sits under it).
    public var touch: Double? { palmRest ?? battery }
}

/// Reads fans and temperatures straight from the SMC. Needs no privileges.
public final class SensorReader: @unchecked Sendable {
    public let chip: ChipInfo
    public let fanCount: Int

    private let smc: SMC
    private let known: [SensorDescriptor]
    private let fanInfo: [(name: String, minimum: Double, maximum: Double)]
    private var extraKeys: [String] = []
    private var extraKeysLoaded = false
    private let lock = NSLock()

    public init() throws {
        let smc = try SMC()
        self.smc = smc
        chip = ChipInfo.current()

        var descriptors = SensorCatalog.descriptors(for: chip.family).filter { Self.isPlausible(smc.number($0.key)) }
        if !descriptors.contains(where: { $0.group.isCPU }) {
            descriptors += Self.discoverFallbackChipSensors(smc)
        }
        known = descriptors

        fanCount = Int(smc.number("FNum") ?? 0)
        let names = Self.fanNames(count: fanCount)
        fanInfo = (0..<fanCount).map { index in
            (names[index], smc.number("F\(index)Mn") ?? 0, smc.number("F\(index)Mx") ?? 0)
        }
    }

    public func read(includeAllSensors: Bool = false) -> ThermalSnapshot {
        var values: [SensorGroup: [Double]] = [:]
        var sensors: [SensorReading] = []
        for descriptor in known {
            guard let value = smc.number(descriptor.key), Self.isPlausible(value) else { continue }
            values[descriptor.group, default: []].append(value)
            if includeAllSensors {
                sensors.append(SensorReading(key: descriptor.key, name: descriptor.name, group: descriptor.group, celsius: value))
            }
        }
        if includeAllSensors {
            for key in unknownTemperatureKeys() {
                guard let value = smc.number(key), Self.isPlausible(value) else { continue }
                sensors.append(SensorReading(key: key, name: key, group: .other, celsius: value))
            }
        }

        let cpuValues = (values[.cpuPerformance] ?? []) + (values[.cpuEfficiency] ?? [])
        let fans = fanInfo.enumerated().map { index, info in
            FanState(id: index,
                     name: info.name,
                     actual: max(0, smc.number("F\(index)Ac") ?? 0),
                     target: max(0, smc.number("F\(index)Tg") ?? 0),
                     minimum: info.minimum,
                     maximum: info.maximum,
                     mode: Int(smc.number("F\(index)Md") ?? 0))
        }

        return ThermalSnapshot(
            timestamp: Date(),
            cpu: Self.average(cpuValues),
            cpuHottest: cpuValues.max(),
            gpu: Self.average(values[.gpu] ?? []),
            palmRest: values[.palmRest]?.max(),
            battery: values[.battery]?.max(),
            ssd: values[.storage]?.max(),
            memory: Self.average(values[.memory] ?? []),
            wifi: values[.wireless]?.max(),
            fans: fans,
            sensors: sensors
        )
    }

    // MARK: Private

    /// Temperature keys the catalog doesn't name, discovered once on first use.
    private func unknownTemperatureKeys() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        if !extraKeysLoaded {
            let knownKeys = Set(known.map(\.key))
            extraKeys = ((try? smc.allKeys()) ?? []).filter { key in
                guard key.hasPrefix("T"), !knownKeys.contains(key),
                      let value = try? smc.read(key), value.type == "flt "
                else { return false }
                return Self.isPlausible(value.doubleValue)
            }
            extraKeysLoaded = true
        }
        return extraKeys
    }

    private static func discoverFallbackChipSensors(_ smc: SMC) -> [SensorDescriptor] {
        let keys = ((try? smc.allKeys()) ?? []).sorted()
        var result: [SensorDescriptor] = []
        for (prefix, group) in SensorCatalog.fallbackPrefixes {
            let matching = keys.filter { key in
                guard key.hasPrefix(prefix), let value = try? smc.read(key), value.type == "flt " else { return false }
                return isPlausible(value.doubleValue)
            }
            let label = group == .gpu ? "GPU sensor" : "CPU sensor"
            result += matching.enumerated().map { SensorDescriptor(key: $1, name: "\(label) \($0 + 1)", group: group) }
        }
        return result
    }

    private static func fanNames(count: Int) -> [String] {
        switch count {
        case 1: return ["Fan"]
        case 2: return ["Left fan", "Right fan"]
        default: return (0..<count).map { "Fan \($0 + 1)" }
        }
    }

    private static func isPlausible(_ value: Double?) -> Bool {
        guard let value else { return false }
        return value > 5 && value < 130
    }

    private static func average(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
