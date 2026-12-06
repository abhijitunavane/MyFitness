import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// The picture shared after a workout (dark, lime numbers), 1080 × 1350 for Instagram and friends.
struct ShareCardView: View {
    let card: ShareCard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("MYFITNESS").font(.system(size: 30, weight: .heavy)).tracking(6).foregroundStyle(Theme.work)
            Text(card.date.formatted(date: .long, time: .omitted))
                .font(.system(size: 30, weight: .medium)).foregroundStyle(Theme.muted).padding(.top, 8)
            Spacer()
            Text(card.title).font(.system(size: 84, weight: .bold)).foregroundStyle(.white)
                .lineLimit(3).minimumScaleFactor(0.5)
            Spacer()
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 48) {
                ForEach(card.stats, id: \.label) { stat in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(stat.value).font(.system(size: 96, weight: .bold)).monospacedDigit()
                            .foregroundStyle(Theme.work).minimumScaleFactor(0.5).lineLimit(1)
                        Text(stat.label.uppercased()).font(.system(size: 28, weight: .semibold)).tracking(3)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            Spacer()
            if let footer = card.footer {
                Label(footer, systemImage: "flame.fill").font(.system(size: 36, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .padding(80)
        .frame(width: 1080, height: 1350, alignment: .topLeading)
        .background(Theme.background)
    }
}

/// The card as a PNG, for ShareLink.
struct ShareCardImage: Transferable {
    let card: ShareCard

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            try await MainActor.run {
                let renderer = ImageRenderer(content: ShareCardView(card: item.card))
                renderer.scale = 1
                guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
                return data
            }
        }
    }
}

extension ShareCard {
    init(record: WorkoutRecord, log: WorkoutLog) {
        self.init(record: record, streak: Program.current.streak(log.records, today: record.start))
    }
}

/// A share button for a logged workout.
struct ShareWorkoutButton: View {
    let record: WorkoutRecord
    @ObservedObject private var log = WorkoutLog.shared

    var body: some View {
        let card = ShareCard(record: record, log: log)
        ShareLink(item: ShareCardImage(card: card),
                  preview: SharePreview(card.title, image: Image(systemName: "figure.highintensity.intervaltraining"))) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }
}

/// The card as it will look, with a Share button (from a workout in Calendar).
struct ShareCardSheet: View {
    let record: WorkoutRecord
    @ObservedObject private var log = WorkoutLog.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let scale = min(geo.size.width / 1080, geo.size.height / 1350)
                ShareCardView(card: ShareCard(record: record, log: log))
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: 1080 * scale, height: 1350 * scale, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .frame(maxWidth: .infinity)
            }
            .padding()
            .navigationTitle("Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { ShareWorkoutButton(record: record) }
            }
        }
        .preferredColorScheme(.dark)
    }
}
