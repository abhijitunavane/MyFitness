import SwiftUI

/// Settings → My dumbbells: the pairs you own. Weights are only offered in these sizes.
struct DumbbellSettingsView: View {
    @ObservedObject private var settings = DumbbellSettings.shared
    private let columns = [GridItem(.adaptive(minimum: 58), spacing: 8)]

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(DumbbellSet.sizes, id: \.self) { kg in chip(kg) }
                }
                .padding(.vertical, 6)
                .disabled(settings.set.adjustable)
                .opacity(settings.set.adjustable ? 0.4 : 1)
                Text(settings.set.adjustable ? "kg · any weight" : "kg · \(settings.set.owned.count) pairs")
                    .font(.footnote).foregroundStyle(.secondary)
            } footer: {
                Text("Tap the pairs you own. Weights are only offered in these sizes: in the workout editor, after a workout and on the watch.")
            }
            Section {
                Toggle("Adjustable dumbbells", isOn: $settings.set.adjustable)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Adjustable: any weight in 0.5 kg steps instead.")
                    Text(suggestion)
                }
            }
        }
        .navigationTitle("My dumbbells")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func chip(_ kg: Double) -> some View {
        let on = settings.set.owned.contains(kg)
        return Button { settings.set.toggle(kg) } label: {
            Text(DumbbellWeight.number(kg))
                .font(.system(size: 16, weight: .bold)).monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(on ? Theme.background : Theme.muted)
                .background(on ? Theme.work : Theme.track, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(DumbbellWeight.text(kg))")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// "This phase suggests 5 kg; with these pairs a lighter week is 4 kg."
    private var suggestion: String {
        let program = Program.current
        let today = Date()
        return "This phase suggests \(DumbbellWeight.text(program.usualKg(on: today))); with these pairs a lighter week is \(DumbbellWeight.text(program.lighterKg(on: today)))."
    }
}
