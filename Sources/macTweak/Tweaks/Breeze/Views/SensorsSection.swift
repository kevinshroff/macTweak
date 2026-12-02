import BreezeCore
import SwiftUI

/// Grouped temperature tiles, with every raw sensor one click away.
struct SensorsSection: View {
    @Environment(AppModel.self) private var model
    @State private var showAll = false

    var body: some View {
        let snapshot = model.snapshot
        let unit = model.settings.unit
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                tile("cpu", "CPU", snapshot.cpu, detail: snapshot.cpuHottest.map { "hottest \(Format.temperature($0, unit))" }, chip: true)
                tile("square.stack.3d.up.fill", "GPU", snapshot.gpu, chip: true)
                tile("hand.raised.fill", "Palm rest", snapshot.palmRest, chip: false)
                tile("battery.75percent", "Battery", snapshot.battery, chip: false)
                tile("memorychip", "Memory", snapshot.memory, chip: true)
                tile("internaldrive", "SSD", snapshot.ssd, chip: true)
                tile("wifi", "Wi-Fi", snapshot.wifi, chip: true)
            }

            DisclosureGroup(isExpanded: $showAll) {
                allSensors
                    .padding(.top, 8)
            } label: {
                Text("All sensors")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: showAll) { _, expanded in
            model.showsAllSensors = expanded
        }
        .onDisappear {
            model.showsAllSensors = false
        }
    }

    @ViewBuilder
    private func tile(_ symbol: String, _ title: String, _ celsius: Double?, detail: String? = nil, chip: Bool) -> some View {
        if let celsius {
            let color = chip ? Palette.chip(celsius) : Palette.touch(celsius)
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(0.14)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(Format.temperature(celsius, model.settings.unit))
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: celsius))
                        if let detail {
                            Text(detail)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.035)))
        }
    }

    @ViewBuilder
    private var allSensors: some View {
        let groups = Dictionary(grouping: model.allSensors, by: \.group)
        if model.allSensors.isEmpty {
            HStack {
                ProgressView().controlSize(.small)
                Text("Reading sensors…").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(SensorGroup.allCases, id: \.self) { group in
                    if let sensors = groups[group], !sensors.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group == .other ? "Other (raw SMC keys)" : group.title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 6, alignment: .leading)],
                                      alignment: .leading, spacing: 4) {
                                ForEach(sensors) { sensor in
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(group == .palmRest || group == .battery ? Palette.touch(sensor.celsius) : Palette.chip(sensor.celsius))
                                            .frame(width: 6, height: 6)
                                        Text(sensor.name)
                                            .font(.system(size: 11))
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        Text(Format.temperature(sensor.celsius, model.settings.unit))
                                            .font(.system(size: 11, weight: .medium, design: .rounded))
                                            .monospacedDigit()
                                    }
                                    .help(sensor.key)
                                    .padding(.trailing, 10)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
