import Charts
import SwiftUI

/// Weight and waist over time: a chart, the 7-day average, the change since the first entry,
/// and every entry. Saved to the Health app too.
struct BodyLogView: View {
    @ObservedObject private var bodyLog = BodyLog.shared
    @State private var kind: BodyEntry.Kind = .weight
    @State private var adding = false
    @State private var editingHeight = false
    @State private var editingGoal = false

    var body: some View {
        let entries = bodyLog.entries(kind)
        List {
            Section {
                BMICard(weights: bodyLog.entries(.weight), heightCm: bodyLog.heightCm) { editingHeight = true }
                if let height = bodyLog.heightCm {
                    Button { editingHeight = true } label: {
                        HStack {
                            Text("Height").foregroundStyle(.primary)
                            Spacer()
                            Text("\(height.formatted(.number.precision(.fractionLength(0...1)))) cm")
                                .foregroundStyle(.secondary).monospacedDigit()
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } footer: {
                if bodyLog.heightCm != nil {
                    Text("BMI uses your latest weight. Height comes from Health; tap to change it.")
                }
            }
            Picker("Measurement", selection: $kind) {
                ForEach(BodyEntry.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            Section {
                BodySummary(kind: kind, entries: entries)
                if kind == .weight, let goal = bodyLog.goal, let latest = entries.last?.value {
                    GoalStatusRow(goal: goal, latest: latest, rate: WeightGoal.weeklyRate(entries, on: .now))
                }
                if entries.count >= 2 {
                    BodyChart(kind: kind, entries: entries, plan: kind == .weight ? bodyLog.goal?.plan(entries) : nil)
                }
            }
            if kind == .weight {
                Section {
                    Button { editingGoal = true } label: {
                        HStack {
                            Text("Goal weight").foregroundStyle(.primary)
                            Spacer()
                            Text(bodyLog.goal.map { "\($0.kg.formatted(.number.precision(.fractionLength(0...1)))) kg by \($0.by.formatted(date: .abbreviated, time: .omitted))" } ?? "Set")
                                .foregroundStyle(.secondary).monospacedDigit()
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } footer: {
                    Text("From when you set the goal: the green band is 0.25–0.75 kg a week, a safe pace for fat loss; the dashed line goes straight to the goal.")
                }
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
        .sheet(isPresented: $editingGoal) {
            GoalEditor(goal: bodyLog.goal, latest: entries.last?.value,
                       defaultDate: WeightGoal.defaultDate(programStart: PlanSettings.shared.program.start))
        }
        .sheet(isPresented: $editingHeight) {
            HeightEditor(heightCm: bodyLog.heightCm, latestWeight: bodyLog.entries(.weight).last?.value)
        }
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
    /// The goal's band and line, drawn from the first weigh-in to the goal date.
    var plan: WeightGoal.Plan? = nil

    var body: some View {
        let values = entries.map(\.value) + (plan.map { [$0.goal.kg] } ?? [])
        let lo = (values.min() ?? 0) - 1, hi = (values.max() ?? 0) + 1
        let days = plan.map { p in stride(from: p.start, through: p.goal.by, by: 7 * 86_400).map { $0 } + [p.goal.by] } ?? []
        Chart {
            if let plan {
                ForEach(days, id: \.self) { d in
                    AreaMark(x: .value("Date", d), yStart: .value("lo", plan.band(at: d).lo), yEnd: .value("hi", plan.band(at: d).hi),
                             series: .value("s", "band"))
                        .foregroundStyle(Theme.work.opacity(0.12))
                }
                ForEach(days, id: \.self) { d in
                    LineMark(x: .value("Date", d), y: .value(kind.unit, plan.line(at: d)), series: .value("s", "goal"))
                        .foregroundStyle(Theme.work)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                }
            }
            ForEach(entries) { e in
                LineMark(x: .value("Date", e.date), y: .value(kind.unit, e.value), series: .value("s", "weight"))
                    .foregroundStyle(Theme.rest)
                PointMark(x: .value("Date", e.date), y: .value(kind.unit, e.value))
                    .foregroundStyle(Theme.rest)
            }
        }
        .chartYScale(domain: lo...hi)
        .chartYAxisLabel(kind.unit)
        .frame(height: 180)
    }
}

/// BMI from the latest weight: the number, its WHO category on a coloured scale, and the healthy
/// weight range for the height. Without a height, a button to add one.
struct BMICard: View {
    let weights: [BodyEntry]
    let heightCm: Double?
    let addHeight: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("BMI").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if let h = heightCm, let change = BMI.change(weights, heightCm: h) {
                    Text("\(change > 0 ? "+" : "")\(change.formatted(.number.precision(.fractionLength(1)))) since start")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let h = heightCm, let weight = weights.last?.value {
                let bmi = BMI.value(weightKg: weight, heightCm: h)
                let category = BMI.Category(bmi)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(bmi.formatted(.number.precision(.fractionLength(1))))
                        .font(.system(size: 40, weight: .bold)).monospacedDigit()
                    Text(category.title).font(.headline).foregroundStyle(Self.color(category))
                }
                BMIScale(bmi: bmi)
                Text(advice(weight: weight, heightCm: h)).font(.subheadline).foregroundStyle(.secondary)
            } else if heightCm == nil {
                Text("Add your height once to see your BMI. Health doesn't have it yet.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Add height", action: addHeight)
                    .buttonStyle(.borderedProminent).tint(Theme.work).foregroundStyle(.black)
            } else {
                Text("Add a weight to see your BMI.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func advice(weight: Double, heightCm: Double) -> String {
        let range = BMI.healthyWeight(heightCm: heightCm)
        let kg = { (v: Double) in v.formatted(.number.precision(.fractionLength(0...1))) }
        let h = kg(heightCm)
        let base = "Healthy range for \(h) cm: \(kg(range.lowerBound))–\(kg(range.upperBound)) kg."
        switch BMI.toHealthy(weightKg: weight, heightCm: heightCm) {
        case let d? where d > 0: return base + " \(kg(d)) kg to go."
        case let d?: return base + " \(kg(-d)) kg to gain."
        case nil: return base + " You're in it."
        }
    }

    static func color(_ c: BMI.Category) -> Color {
        switch c {
        case .under: Theme.rest
        case .healthy: Theme.work
        case .over: Theme.energy
        case .obese: Theme.heart
        }
    }
}

/// 15 to 35 on a bar in the four category colours, with a marker at the BMI.
struct BMIScale: View {
    let bmi: Double
    private static let lo = 15.0, hi = 35.0
    private static let bands: [(Double, Double, BMI.Category)] = [(15, 18.5, .under), (18.5, 25, .healthy),
                                                                  (25, 30, .over), (30, 35, .obese)]

    var body: some View {
        GeometryReader { geo in
            let x = { (v: Double) in (min(max(v, Self.lo), Self.hi) - Self.lo) / (Self.hi - Self.lo) * geo.size.width }
            ZStack(alignment: .topLeading) {
                ForEach(Self.bands, id: \.0) { band in
                    Capsule().fill(BMICard.color(band.2))
                        .frame(width: max(x(band.1) - x(band.0) - 2, 0), height: 8)
                        .offset(x: x(band.0), y: 10)
                }
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: 10))
                    .offset(x: x(bmi) - 5, y: 0)
                ForEach([18.5, 25, 30], id: \.self) { v in
                    Text(v.formatted(.number.precision(.fractionLength(0...1)))).font(.caption2).foregroundStyle(.secondary)
                        .fixedSize().frame(width: 30).offset(x: x(v) - 15, y: 20)
                }
            }
        }
        .frame(height: 34)
        .accessibilityElement()
        .accessibilityLabel("BMI \(bmi.formatted()) on a scale: under 18.5 underweight, 18.5 to 25 healthy, 25 to 30 overweight, 30 and over obese")
    }
}

/// Your height, once: saved to Health, with the BMI it gives.
private struct HeightEditor: View {
    let heightCm: Double?
    let latestWeight: Double?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Height") {
                        HStack {
                            TextField("175", text: $text)
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($focused)
                            Text("cm").foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("From 100 to 250 cm. Saved to Health as your height, so other apps see it too.")
                }
                if let h = value, let w = latestWeight {
                    let bmi = BMI.value(weightKg: w, heightCm: h)
                    Section("Your BMI will be") {
                        HStack(alignment: .firstTextBaseline) {
                            Text(bmi.formatted(.number.precision(.fractionLength(1)))).font(.title2.bold()).monospacedDigit()
                            Text(BMI.Category(bmi).title).fontWeight(.semibold).foregroundStyle(BMICard.color(BMI.Category(bmi)))
                        }
                    }
                }
            }
            .navigationTitle("Your height")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let h = value else { return }
                        Task { await BodyHealth.saveHeight(h) }
                        dismiss()
                    }
                    .disabled(value == nil)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            if let heightCm { text = heightCm.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) }
            focused = true
        }
    }

    /// Accepts "175,5" too.
    private var value: Double? {
        guard let v = Double(text.replacingOccurrences(of: ",", with: ".")) else { return nil }
        return BMI.heightRange.contains(v) ? v : nil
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

/// "84 kg · On track · goal 75 kg", then this rate, the target rate and kg to go.
struct GoalStatusRow: View {
    let goal: WeightGoal
    let latest: Double
    let rate: Double?

    var body: some View {
        let status = goal.status(latest: latest, rate: rate)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(status?.title ?? "Need 2 weeks of weigh-ins").font(.headline).foregroundStyle(color(status))
                Spacer()
                Text("goal \(goal.kg.formatted(.number.precision(.fractionLength(0...1)))) kg").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack {
                stat(rate.map { "\($0 > 0 ? "+" : "")\($0.formatted(.number.precision(.fractionLength(1)))) kg" } ?? "--", "a week, last 4", color(status))
                stat("−0.5 kg", "target a week", .primary)
                stat("\(goal.toGo(latest: latest).formatted(.number.precision(.fractionLength(0...1)))) kg", "to go", .primary)
            }
            if let status { Text(status.advice).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
    }

    private func stat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).monospacedDigit().foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func color(_ s: WeightGoal.Status?) -> Color {
        switch s {
        case .onTrack?, .reached?: return Theme.work
        case .losingFast?: return Theme.energy
        case .behind?: return Theme.rest
        case nil: return .secondary
        }
    }
}

/// Set or clear the goal weight and its date.
struct GoalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var kg: Double
    @State private var by: Date
    private let hasGoal: Bool
    private let latest: Double?
    private let setOn: Date?
    private let startKg: Double?

    init(goal: WeightGoal?, latest: Double?, defaultDate: Date) {
        self.latest = latest
        setOn = goal?.setOn
        startKg = goal?.startKg
        _kg = State(initialValue: goal?.kg ?? ((latest ?? 80) - 5).rounded())
        _by = State(initialValue: goal?.by ?? max(defaultDate, Date().addingTimeInterval(28 * 86_400)))
        hasGoal = goal != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Stepper(value: $kg, in: 30...250, step: 0.5) {
                    LabeledContent("Goal weight", value: "\(kg.formatted(.number.precision(.fractionLength(0...1)))) kg")
                }
                DatePicker("By", selection: $by, in: Date()..., displayedComponents: .date)
                if hasGoal {
                    Button("Remove goal", role: .destructive) { BodyLog.shared.setGoal(nil); dismiss() }
                }
            }
            .navigationTitle("Weight goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        // Kept from when the goal was first set, so the band doesn't move on an edit.
                        BodyLog.shared.setGoal(WeightGoal(kg: kg, by: by, setOn: setOn ?? (latest == nil ? nil : Date()),
                                                          startKg: startKg ?? latest))
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .preferredColorScheme(.dark)
    }
}
