import SwiftUI

/// The muscle map's fixed inputs, loaded once: the table, the plan week the colours are set against,
/// and the body art. Each is nil only if a bundled file is missing.
@MainActor
final class MuscleMapData {
    static let shared = MuscleMapData()

    let resolver: MuscleResolver?
    let levels: MuscleLevels?
    let art: BodyArt? = BodyArt.shared
    /// Built-in timelines read from the bundle, once each (for records whose workout was deleted).
    private var bundled: [String: WorkoutTimeline?] = [:]

    private init() {
        let resolver = MuscleTable.bundled().map { MuscleResolver(table: $0) }
        self.resolver = resolver
        if let resolver, let a = WorkoutTimeline.bundled("cbKkB3POqaY"), let b = WorkoutTimeline.bundled("WxAkMuXERBE") {
            levels = MuscleLevels(reference: MuscleVolume.reference(bodyweight: a, weights: b, resolver: resolver))
        } else {
            levels = nil
        }
    }

    func report(_ records: [WorkoutRecord], period: MuscleReport.Period, now: Date = .now) -> MuscleReport? {
        guard let resolver, let levels else { return nil }
        return MuscleReport(records: records, period: period, now: now, calendar: .current, timeline: timeline,
                            skipped: { SkipStore.shared.peek($0) }, resolver: resolver, levels: levels)
    }

    func workout(_ record: WorkoutRecord, in records: [WorkoutRecord]) -> WorkoutMuscles? {
        guard let resolver, let levels else { return nil }
        return WorkoutMuscles(record: record, allRecords: records, calendar: .current, timeline: timeline,
                              skipped: { SkipStore.shared.peek($0) }, resolver: resolver, levels: levels)
    }

    private func timeline(_ id: String) -> WorkoutTimeline? {
        if let t = WorkoutStore.shared.timeline(id) { return t }
        if let cached = bundled[id] { return cached }
        let t = WorkoutTimeline.bundled(id)
        bundled[id] = t
        return t
    }

    private var bodies: [BodySex: Body3DMesh?] = [:]

    /// The 3D body of a sex once it has loaded (nil before, or if its file is missing or broken).
    func loadedBody3D(_ sex: BodySex) -> Body3DMesh?? { bodies[sex] }

    /// Reads the 3D body of a sex off the main thread, once.
    func body3D(_ sex: BodySex) async -> Body3DMesh? {
        if let cached = bodies[sex] { return cached }
        let mesh = await Task.detached(priority: .userInitiated) { try? Body3DMesh.bundled(sex) }.value
        bodies[sex] = mesh
        return mesh
    }

    /// The body drawn: shaped by today's BMI and waist when Body has a height and a recent weight.
    func shape(_ body: BodyLog) -> BodyShape {
        BodyShape.on(.now, entries: body.all, heightCm: body.heightCm) ?? .reference
    }
}

/// Which body the map draws, until Settings and Apple Health pick it (later step).
enum MuscleMapSettings {
    static let sexKey = "muscleMap.sex"
    static let view3DKey = "muscleMap.3D"
}

/// Front and back side by side.
struct BodyPair: View {
    let art: BodyArt
    var levels: [MuscleID: Int]
    var sex: BodySex = .male
    var shape: BodyShape = .reference
    var height: CGFloat = 170
    var labels = true

    var body: some View {
        HStack(spacing: 18) {
            ForEach(BodyArt.Facing.allCases, id: \.self) { f in
                VStack(spacing: 4) {
                    BodyMapView(art: art, facing: f, sex: sex, shape: shape, levels: levels).frame(height: height)
                    if labels {
                        Text(f == .front ? "Front" : "Back").font(.caption).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// "Not yet ⋯ Less ● ● ● ● More"
/// The 3D body's key: lime where a muscle worked, warm at its edge.
struct Muscle3DLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            key(MuscleMapColors.fill(level: 4), "Worked")
            key(Color(red: 0xC0 / 255, green: 0x7A / 255, blue: 0x2E / 255), "Edge of the muscle")
        }
        .font(.caption)
        .foregroundStyle(Theme.muted)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Colours: lime is a worked muscle, brighter is more; its edge is amber")
    }

    private func key(_ colour: Color, _ title: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(colour).frame(width: 10, height: 10)
            Text(title)
        }
    }
}

struct MuscleLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Circle().strokeBorder(MuscleMapColors.untrainedOutline, style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
                    .frame(width: 10, height: 10)
                Text("Not yet")
            }
            HStack(spacing: 4) {
                Text("Less")
                ForEach(1...4, id: \.self) { Circle().fill(MuscleMapColors.fill(level: $0)).frame(width: 10, height: 10) }
                Text("More")
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.muted)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Colours: darker is less, brighter lime is more, a dashed outline is not trained yet")
    }
}

/// A muscle that hasn't been trained: a chip with a dashed outline.
struct UntrainedChip: View {
    let muscle: MuscleID
    var body: some View {
        Text(muscle.title)
            .font(.footnote)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .overlay(Capsule().strokeBorder(MuscleMapColors.untrainedOutline, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
    }
}

/// Chips that wrap onto more lines.
struct WrapRow<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        FlowLayout(spacing: 8) { content }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let limit = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? .infinity
        let rows = arrange(width: limit, subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: limit.isFinite ? limit : width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = Self.size(subviews[i], width: bounds.width)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y + (row.height - size.height) / 2),
                                  proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    /// Its natural size, but never wider than a row (a long chip at a large text size wraps inside).
    private static func size(_ view: LayoutSubview, width: CGFloat) -> CGSize {
        let natural = view.sizeThatFits(.unspecified)
        guard width.isFinite, natural.width > width else { return natural }
        return view.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    private struct Row { var items: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, s) in subviews.enumerated() {
            let size = Self.size(s, width: width)
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
            }
            var r = rows[rows.count - 1]
            r.width += (r.items.isEmpty ? 0 : spacing) + size.width
            r.height = max(r.height, size.height)
            r.items.append(i)
            rows[rows.count - 1] = r
        }
        return rows
    }
}

/// Progress: "Muscles this week", tapping through to the full map.
struct MuscleWeekCard: View {
    @ObservedObject private var log = WorkoutLog.shared
    @ObservedObject private var bodyLog = BodyLog.shared
    @ObservedObject private var skips = SkipStore.shared
    @AppStorage(MuscleMapSettings.sexKey) private var sex: BodySex = .male
    private let data = MuscleMapData.shared

    var body: some View {
        if let art = data.art, let report = data.report(log.records, period: .thisWeek) {
            let untrained = report.untrained
            NavigationLink { MuscleMapScreen() } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Muscles this week").font(.headline)
                        Spacer()
                        Text("\(report.trainedCount)").font(.headline.monospacedDigit()).foregroundStyle(Theme.work)
                        Text("of \(MuscleID.allCases.count) trained").font(.subheadline).foregroundStyle(Theme.muted)
                    }
                    BodyPair(art: art, levels: report.levels, sex: sex, shape: data.shape(bodyLog), height: 150)
                    MuscleLegend()
                    if !untrained.isEmpty, report.trainedCount > 0 {
                        WrapRow {
                            Text("Not trained yet:").font(.footnote).foregroundStyle(Theme.muted)
                            ForEach(untrained) { UntrainedChip(muscle: $0) }
                        }
                    }
                    if report.trainedCount == 0 {
                        Text("Nothing yet this week: the map fills in as you train.").font(.footnote).foregroundStyle(Theme.muted)
                    }
                    if let note = MuscleMapScreen.unmappedNote(report, names: false) {
                        Text(note).font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
                .padding(.vertical, 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Muscles this week, \(report.trainedCount) of \(MuscleID.allCases.count) trained")
            .accessibilityHint("Shows the muscle map")
        }
    }
}

/// The full muscle map: period, Volume or Balance, both sides, and each muscle's minutes and sets.
struct MuscleMapScreen: View {
    enum Mode: String, CaseIterable, Identifiable {
        case volume = "Volume", balance = "Balance"
        var id: String { rawValue }
    }

    @ObservedObject private var log = WorkoutLog.shared
    @ObservedObject private var bodyLog = BodyLog.shared
    @ObservedObject private var skips = SkipStore.shared
    @AppStorage(MuscleMapSettings.sexKey) private var sex: BodySex = .male
    @State private var period: MuscleReport.Period = .thisWeek
    @State private var mode: Mode = .volume
    @AppStorage(MuscleMapSettings.view3DKey) private var show3D = false
    @State private var picked: MuscleID?
    @State private var side: MuscleBody3DView.Side?
    @State private var sideRequest = 0
    /// Bumped when a 3D body finishes loading, so the screen redraws with it.
    @State private var loads = 0
    private let data = MuscleMapData.shared

    var body: some View {
        let _ = loads
        List {
            if let art = data.art, let report = data.report(log.records, period: period) {
                let rows = report.rows
                let untrained = report.untrained
                Section {
                    Picker("Period", selection: $period) {
                        ForEach(MuscleReport.Period.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    HStack(spacing: 8) {
                        Picker("Show", selection: $mode) {
                            ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Picker("View", selection: $show3D) {
                            Text("2D").tag(false)
                            Text("3D").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 96)
                    }
                    if show3D, case let .some(.some(mesh)) = data.loadedBody3D(sex) {
                        body3D(mesh, report: report)
                    } else if show3D, data.loadedBody3D(sex) == nil {
                        ProgressView().frame(maxWidth: .infinity).frame(height: 470)
                            .task(id: sex) { _ = await data.body3D(sex); loads += 1 }
                    } else {
                        if show3D {
                            Text("The 3D body couldn't load, so here it is in 2D.").font(.footnote).foregroundStyle(Theme.muted)
                        }
                        BodyPair(art: art, levels: shown(report), sex: sex, shape: data.shape(bodyLog), height: 260)
                            .padding(.vertical, 6)
                    }
                    if show3D, case .some(.some) = data.loadedBody3D(sex) {
                        Muscle3DLegend()
                    } else {
                        MuscleLegend()
                    }
                } footer: {
                    if let line = shapeLine { Text(line) }
                }
                Section {
                    if report.trainedCount == 0 {
                        Text("Nothing trained \(periodPhrase) yet: the map fills in as you train.").foregroundStyle(Theme.muted)
                    } else {
                        Text("\(report.trainedCount) of \(MuscleID.allCases.count) muscles trained \(periodPhrase)")
                            .font(.subheadline.weight(.semibold))
                        if !untrained.isEmpty {
                            WrapRow {
                                Text("Not yet:").font(.footnote).foregroundStyle(Theme.muted)
                                ForEach(untrained) { UntrainedChip(muscle: $0) }
                            }
                        }
                    }
                } footer: {
                    if report.estimated {
                        Text("Some workouts are from before exercise times were saved, so their part is estimated.")
                    }
                }
                if !rows.isEmpty {
                Section {
                    ForEach(rows) { row in
                        HStack {
                            Circle().fill(MuscleMapColors.fill(level: report.levels[row.muscle] ?? 0)).frame(width: 10, height: 10)
                            Text(row.muscle.title)
                            Spacer()
                            Text(rowValue(row)).monospacedDigit().foregroundStyle(Theme.muted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if !untrained.isEmpty {
                        HStack {
                            Text(untrained.map(\.title).joined(separator: ", ")).foregroundStyle(Theme.muted)
                            Spacer()
                            Text("not yet").foregroundStyle(Theme.muted)
                        }
                    }
                } header: {
                    Text("By muscle · minutes · sets")
                } footer: {
                    if let note = Self.unmappedNote(report, names: true) { Text(note) }
                }
                }
            } else {
                Text("The muscle map couldn't load its data.").foregroundStyle(Theme.muted)
            }
        }
        .navigationTitle("Muscles")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func body3D(_ mesh: Body3DMesh, report: MuscleReport) -> some View {
        MuscleBody3DView(mesh: mesh, shape: data.shape(bodyLog), levels: shown(report), selected: picked,
                         side: side, sideRequest: sideRequest, onPick: { picked = $0 }, onDrag: { side = nil })
            .id(sex) // the view keeps the mesh it was made with, so a new sex makes a new view
            .frame(height: 470)
            .listRowInsets(EdgeInsets())
        HStack(spacing: 8) {
            ForEach(MuscleBody3DView.Side.allCases) { s in
                Button(s.rawValue) {
                    side = s
                    sideRequest += 1
                }
                .buttonStyle(.bordered)
                .tint(side == s ? Theme.work : .secondary)
            }
        }
        .frame(maxWidth: .infinity)
        if let picked {
            Text(report.line(for: picked)).font(.subheadline)
        } else {
            Text("Drag to turn · pinch to zoom · tap a muscle").font(.caption).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
        }
    }

    /// "2 min not mapped (Bulgarian Split Squat)", from 30 s; at most three names.
    static func unmappedNote(_ report: MuscleReport, names: Bool) -> String? {
        guard report.unmappedSeconds >= 30 else { return nil }
        let minutes = "\(max(1, Int((report.unmappedSeconds / 60).rounded()))) min not mapped"
        guard names, !report.unmappedNames.isEmpty else { return minutes }
        let shown = report.unmappedNames.prefix(3).joined(separator: ", ")
        let more = report.unmappedNames.count > 3 ? " and \(report.unmappedNames.count - 3) more" : ""
        return "\(minutes) (\(shown)\(more))."
    }

    /// Balance shows only trained or not: every trained muscle the same lime.
    private func shown(_ report: MuscleReport) -> [MuscleID: Int] {
        mode == .volume ? report.levels : report.levels.mapValues { $0 > 0 ? 3 : 0 }
    }

    private var periodPhrase: String {
        switch period {
        case .thisWeek: "this week"
        case .last7Days: "in the last 7 days"
        case .fourWeeks: "in 4 weeks"
        }
    }

    private func rowValue(_ row: MuscleReport.Row) -> String {
        let minutes = max(1, Int(row.minutes.rounded()))
        let sets = Int(row.sets.rounded())
        return sets > 0 ? "\(minutes) min · \(sets)" : "\(minutes) min"
    }

    /// "Your shape, from BMI 27.4 and waist (6 Dec)"
    private var shapeLine: String? {
        guard let height = bodyLog.heightCm,
              let weight = bodyLog.entries(.weight).last(where: { abs($0.date.timeIntervalSinceNow) <= 14 * 86_400 }) else { return nil }
        let bmi = BMI.value(weightKg: weight.value, heightCm: height)
        let waist = bodyLog.entries(.waist).last(where: { abs($0.date.timeIntervalSinceNow) <= 30 * 86_400 })
        let bmiText = bmi.formatted(.number.precision(.fractionLength(1)))
        if let waist {
            return "Your shape, from BMI \(bmiText) and waist (\(waist.date.formatted(.dateTime.day().month())))"
        }
        return "Your shape, from BMI \(bmiText)"
    }
}

/// Workout summary: "Today's muscles", front and back, and how the week stands.
struct TodaysMusclesSection: View {
    let record: WorkoutRecord
    @ObservedObject private var log = WorkoutLog.shared
    @ObservedObject private var bodyLog = BodyLog.shared
    @ObservedObject private var skips = SkipStore.shared
    @AppStorage(MuscleMapSettings.sexKey) private var sex: BodySex = .male
    private let data = MuscleMapData.shared

    var body: some View {
        if let art = data.art, let m = data.workout(record, in: log.records) {
            Section("Today's muscles") {
                BodyPair(art: art, levels: m.levels, sex: sex, shape: data.shape(bodyLog), height: 150)
                VStack(alignment: .leading, spacing: 4) {
                    if !m.most.isEmpty { Text("Most: \(WorkoutMuscles.list(m.most)).") }
                    Text("Week so far: \(m.weekTrained) of \(MuscleID.allCases.count) muscles.").foregroundStyle(Theme.muted)
                    if !m.newThisWeek.isEmpty {
                        Text("New this week: \(WorkoutMuscles.list(m.newThisWeek))").foregroundStyle(Theme.work)
                    }
                    if !m.stillToDo.isEmpty {
                        Text("Still to do: \(WorkoutMuscles.list(m.stillToDo))").foregroundStyle(Theme.muted)
                    }
                }
                .font(.subheadline)
            }
        }
    }
}
