import Charts
import SwiftUI

/// How storage has changed over time, and when the iPhone may fill up (SH-1 to SH-3).
struct StorageHistoryView: View {
    @Environment(LibraryModel.self) private var model
    @State private var range = 90

    private static let ranges = [30, 90, 365]

    var body: some View {
        let cutoff = Date.now.addingTimeInterval(-Double(range) * 86_400)
        let samples = model.storageHistory.filter { $0.date >= cutoff }
        let deletes = model.deletionLog.filter { $0.date >= cutoff }

        List {
            Section {
                Picker("Range", selection: $range) {
                    ForEach(Self.ranges, id: \.self) { days in
                        Text(days == 365 ? "1 year" : "\(days) days").tag(days)
                    }
                }
                .pickerStyle(.segmented)

                if samples.count < 2 {
                    Text("GKleaner records storage each day you open it. Check back in a few days to see a trend.")
                        .foregroundStyle(.secondary)
                } else {
                    chart(samples)
                        .frame(height: 220)
                        .padding(.vertical, 8)
                }
            } footer: {
                Text("Blue is space used on this iPhone. Green is your photo library. Each GKleaner cleanup is marked with a dot.")
            }

            Section("Trend") {
                if let growth = StorageHistory.dailyGrowth(model.storageHistory) {
                    LabeledContent(growth >= 0 ? "Filling up by" : "Freeing up by",
                                   value: "\(Fmt.bytes(abs(growth))) a day")
                    if let days = StorageHistory.daysUntilFull(model.storageHistory) {
                        LabeledContent("Full in about", value: days > 365 ? "over a year" : "\(days) days")
                            .foregroundStyle(days < 60 ? Color.red : Color.primary)
                    }
                } else {
                    Text("Not enough readings yet.").foregroundStyle(.secondary)
                }
                if let first = samples.first, let last = samples.last, first.date < last.date {
                    let change = last.used - first.used
                    LabeledContent("Change in this range",
                                   value: (change >= 0 ? "+" : "−") + Fmt.bytes(abs(change)))
                }
                LabeledContent("Freed by GKleaner in this range",
                               value: Fmt.bytes(deletes.reduce(0) { $0 + $1.bytes }))
            }

            if !deletes.isEmpty {
                Section("Cleanups") {
                    ForEach(deletes.reversed()) { entry in
                        LabeledContent {
                            Text(Fmt.bytes(entry.bytes))
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.label)
                                Text("\(entry.count) items · \(Fmt.day(entry.date))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Storage history")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func chart(_ samples: [StorageSample]) -> some View {
        let deletes = model.deletionLog.filter { entry in
            guard let first = samples.first?.date else { return false }
            return entry.date >= first
        }
        return Chart {
            ForEach(samples) { sample in
                LineMark(x: .value("Date", sample.date),
                         y: .value("GB", gigabytes(sample.used)),
                         series: .value("Series", "iPhone used"))
                    .foregroundStyle(Color.blue)
                if let library = sample.libraryBytes {
                    LineMark(x: .value("Date", sample.date),
                             y: .value("GB", gigabytes(library)),
                             series: .value("Series", "Photo library"))
                        .foregroundStyle(Color.green)
                }
            }
            ForEach(deletes) { entry in
                PointMark(x: .value("Date", entry.date),
                          y: .value("GB", gigabytes(usedNear(entry.date, in: samples))))
                    .foregroundStyle(Color.orange)
                    .symbolSize(60)
            }
        }
        .chartYAxisLabel("GB")
        .accessibilityLabel("Storage used over time")
    }

    private func gigabytes(_ bytes: Int64) -> Double {
        Double(bytes) / 1_000_000_000
    }

    private func usedNear(_ date: Date, in samples: [StorageSample]) -> Int64 {
        samples.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }?.used ?? 0
    }
}
