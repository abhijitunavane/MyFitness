import Charts
import SwiftUI

/// Weight and waist over time: a chart, the 7-day average, the change since the first entry,
/// and every entry. Saved to the Health app too.
struct BodyLogView: View {
    @ObservedObject private var bodyLog = BodyLog.shared
    @State private var kind: BodyEntry.Kind = .weight
    @State private var adding = false

    var body: some View {
        let entries = bodyLog.entries(kind)
        List {
            Picker("Measurement", selection: $kind) {
                ForEach(BodyEntry.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            Section {
                BodySummary(kind: kind, entries: entries)
                if entries.count >= 2 { BodyChart(kind: kind, entries: entries) }
            }
            Section("Entries") {
                if entries.isEmpty {
                    Text("No \(kind.title.lowercased()) entries yet. Tap + to add one.").foregroundStyle(.secondary)
                }
                ForEach(entries.reversed()) { e in
                    HStack {
                        Text(e.date.formatted(date: .abbreviated, time: .omitted))
                        Spacer()
                        Text("\(e.value.formatted(.number.precision(.fractionLength(0...1)))) \(kind.unit)")
                            .monospacedDigit()
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) {
                            bodyLog.delete(e.id)
                            Task { await BodyHealth.delete(e) }
                        }
                        .tint(.red)
                    }
                }
            }
        }
        .navigationTitle("Body")
        .toolbar {
            Button { adding = true } label: { Label("Add", systemImage: "plus") }
        }
        .sheet(isPresented: $adding) { AddBodyEntryView(kind: kind) }
        .task { await BodyHealth.refresh() }
    }
}

struct BodySummary: View {
    let kind: BodyEntry.Kind
    let entries: [BodyEntry]

    var body: some View {
        HStack {
            tile(entries.last.map { number($0.value) } ?? "–", "latest")
            tile(BodyStats.sevenDayAverage(entries, on: Date()).map(number) ?? "–", "7-day avg")
            tile(BodyStats.change(entries).map { ($0 > 0 ? "+" : "") + number($0) } ?? "–", "since start")
        }
    }

    private func number(_ v: Double) -> String { "\(v.formatted(.number.precision(.fractionLength(0...1)))) \(kind.unit)" }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(Theme.work)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct BodyChart: View {
    let kind: BodyEntry.Kind
    let entries: [BodyEntry]

    var body: some View {
        let values = entries.map(\.value)
        let lo = (values.min() ?? 0) - 1, hi = (values.max() ?? 0) + 1
        Chart(entries) { e in
            LineMark(x: .value("Date", e.date), y: .value(kind.unit, e.value))
            PointMark(x: .value("Date", e.date), y: .value(kind.unit, e.value))
        }
        .foregroundStyle(Theme.rest)
        .chartYScale(domain: lo...hi)
        .chartYAxisLabel(kind.unit)
        .frame(height: 180)
    }
}

private struct AddBodyEntryView: View {
    let kind: BodyEntry.Kind
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var date = Date()
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent(kind.title) {
                    HStack {
                        TextField(kind == .weight ? "80.5" : "90", text: $text)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .focused($focused)
                        Text(kind.unit).foregroundStyle(.secondary)
                    }
                }
                DatePicker("Date", selection: $date, in: ...Date())
            }
            .navigationTitle("Add \(kind.title.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let v = value else { return }
                        let entry = BodyEntry(kind: kind, date: date, value: v)
                        BodyLog.shared.add(entry)
                        Task { await BodyHealth.save(entry) }
                        dismiss()
                    }
                    .disabled(value == nil)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { focused = true }
    }

    /// Accepts "80,5" too. Weight 20–300 kg, waist 40–200 cm.
    private var value: Double? {
        guard let v = Double(text.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let range: ClosedRange<Double> = kind == .weight ? 20...300 : 40...200
        return range.contains(v) ? v : nil
    }
}
