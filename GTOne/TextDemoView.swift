import SwiftUI

struct TextDemoView: View {
    @State private var draft = ""
    @State private var submitted = ""

    var body: some View {
        VStack(spacing: 16) {
            TextField("Type something", text: $draft)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
                .onSubmit(submit)

            Button("Enter", action: submit)
                .buttonStyle(.borderedProminent)

            if !submitted.isEmpty {
                Text(submitted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer()
        }
        .padding()
        .navigationTitle("Text demo")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func submit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        submitted = trimmed
    }
}
