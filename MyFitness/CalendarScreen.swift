import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Calendar tab: a month of completed workouts, the chosen day's list, and CSV export.
struct CalendarScreen: View {
    @ObservedObject private var log = WorkoutLog.shared
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)!.start
    @State private var selected = Calendar.current.startOfDay(for: .now)
    /// The workout whose share card is open.
    @State private var sharing: WorkoutRecord?
    /// Weeks start on Monday, like the program's weeks.
    private let calendar: Calendar = {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }()

    var body: some View {
        NavigationStack {
            List {
                Section { grid }
                Section(selected.formatted(date: .complete, time: .omitted)) {
                    let records = log.records(on: selected)
                    if records.isEmpty {
                        Text("No workouts").foregroundStyle(.secondary)
                    }
                    ForEach(records) { record in
                        WorkoutRow(record: record)
                            .contextMenu {
                                Button { sharing = record } label: { Label("Share card", systemImage: "square.and.arrow.up") }
                            }
                            .swipeActions(edge: .leading) {
                                Button { sharing = record } label: { Label("Share", systemImage: "square.and.arrow.up") }
                                    .tint(Theme.rest)
                            }
                    }
                        .onDelete { offsets in offsets.map { records[$0].id }.forEach(log.delete) }
                }
            }
            .navigationTitle("Calendar")
            .sheet(item: $sharing) { ShareCardSheet(record: $0) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: WorkoutCSV(records: log.records),
                              preview: SharePreview("MyFitness workouts.csv")) {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                    }
                    .disabled(log.records.isEmpty)
                }
            }
        }
    }

    private var grid: some View {
        VStack(spacing: 10) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous month")
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next month")
            }
            .buttonStyle(.borderless)
            let columns = Array(repeating: GridItem(.flexible()), count: 7)
            LazyVGrid(columns: columns, spacing: 8) {
                // Symbols repeat (T, T, S, S), so they're identified by position.
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) {
                    Text($0.element).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    if let day { dayCell(day) } else { Color.clear.frame(height: 36) }
                }
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let done = !log.records(on: day).isEmpty
        let isSelected = calendar.isDate(day, inSameDayAs: selected)
        return Button { selected = day } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.body.monospacedDigit())
                .frame(maxWidth: .infinity).frame(height: 36)
                .foregroundStyle(done ? Theme.background : .white)
                .background(done ? Theme.work : .clear, in: Circle())
                .overlay(Circle().stroke(isSelected ? Theme.rest : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted) + (done ? ", workout done" : ""))
    }

    /// The month's days, with nils before the 1st so it lands under its weekday.
    private var days: [Date?] {
        let count = calendar.range(of: .day, in: .month, for: month)!.count
        let lead = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead)
            + (0..<count).map { calendar.date(byAdding: .day, value: $0, to: month) }
    }

    private var weekdaySymbols: [String] {
        let s = calendar.veryShortWeekdaySymbols
        return Array(s[(calendar.firstWeekday - 1)...] + s[..<(calendar.firstWeekday - 1)])
    }

    private func shift(_ months: Int) {
        month = calendar.date(byAdding: .month, value: months, to: month)!
    }
}

/// The workout log as a CSV file for the share sheet.
struct WorkoutCSV: Transferable {
    let records: [WorkoutRecord]
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data(WorkoutLog.csv($0.records).utf8) }
            .suggestedFileName("MyFitness workouts.csv")
    }
}
