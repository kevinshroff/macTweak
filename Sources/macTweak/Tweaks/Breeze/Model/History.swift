import BreezeCore
import Foundation

struct HistorySample: Identifiable, Equatable {
    let id: Int
    let date: Date
    let cpu: Double?
    let gpu: Double?
    let palmRest: Double?
    /// Average actual speed across fans.
    let fanRPM: Double
}

/// A fixed-size rolling window of recent readings for the charts.
struct History: Equatable {
    let capacity: Int
    private(set) var samples: [HistorySample] = []
    private var nextID = 0

    init(capacity: Int) {
        self.capacity = capacity
    }

    mutating func append(_ snapshot: ThermalSnapshot) {
        let rpm = snapshot.fans.isEmpty ? 0 : snapshot.fans.map(\.actual).reduce(0, +) / Double(snapshot.fans.count)
        samples.append(HistorySample(id: nextID, date: snapshot.timestamp, cpu: snapshot.cpu, gpu: snapshot.gpu,
                                     palmRest: snapshot.touch, fanRPM: rpm))
        nextID += 1
        if samples.count > capacity {
            samples.removeFirst(samples.count - capacity)
        }
    }
}
