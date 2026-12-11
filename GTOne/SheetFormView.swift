import SwiftUI

struct SheetFormView: View {
    @State private var steps: [SheetSection] = [
        SheetSection(id: "name", title: "Name", answer: ""),
        SheetSection(id: "date", title: "Date", answer: ""),
        SheetSection(id: "notes", title: "Notes", answer: ""),
    ]
    @State private var index = 0
    @State private var showReview = false
    @State private var sendError: String?
    @StateObject private var recognizer = SpeechRecognizer()

    var body: some View {
        Group {
            if showReview {
                review
            } else {
                stepForm
            }
        }
        .padding()
        .navigationTitle(showReview ? "Review" : "Fill out sheet")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: recognizer.transcript) { newValue in
            guard recognizer.isListening, !showReview else { return }
            steps[index].answer = newValue
        }
        .onDisappear {
            recognizer.stop()
        }
    }

    private var stepForm: some View {
        VStack(spacing: 16) {
            Text("\(index + 1) of \(steps.count)")
                .foregroundStyle(.secondary)

            Text(steps[index].title)
                .font(.largeTitle)

            TextEditor(text: $steps[index].answer)
                .frame(minHeight: 120)
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))

            if let errorMessage = recognizer.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button(recognizer.isListening ? "Stop" : "Listen") {
                recognizer.toggle()
            }
            .buttonStyle(.borderedProminent)

            HStack {
                Button("Redo", action: redo)
                Button("Remove text", action: removeText)
            }

            HStack {
                Button("Back", action: goBack)
                    .disabled(index == 0)
                Button("Next", action: goNext)
            }

            Spacer()
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(steps) { step in
                VStack(alignment: .leading, spacing: 4) {
                    Text(step.title)
                        .font(.headline)
                    Text(step.answer.isEmpty ? "—" : step.answer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Button("Send sheet", action: send)
                .buttonStyle(.borderedProminent)

            if let sendError {
                Text(sendError)
                    .foregroundStyle(.red)
            }

            Button("Back") {
                showReview = false
            }

            Spacer()
        }
    }

    private func redo() {
        recognizer.stop()
        steps[index].answer = ""
        recognizer.toggle()
    }

    private func removeText() {
        recognizer.stop()
        steps[index].answer = ""
    }

    private func goBack() {
        recognizer.stop()
        guard index > 0 else { return }
        index -= 1
    }

    private func goNext() {
        recognizer.stop()
        if index + 1 < steps.count {
            index += 1
        } else {
            showReview = true
        }
    }

    private func send() {
        do {
            try SheetFile.send(sections: steps)
            sendError = nil
        } catch {
            sendError = "Could not create the sheet."
        }
    }
}
