import SwiftUI

struct SheetFormView: View {
    @State private var sections: [SheetSection] = [
        SheetSection(id: "engine", title: "Engine", answer: ""),
        SheetSection(id: "trans", title: "Trans/Running Gear", answer: ""),
        SheetSection(id: "suspension", title: "Suspension & Steering", answer: ""),
        SheetSection(id: "braking", title: "Braking System", answer: ""),
        SheetSection(id: "tyres", title: "Tyres", answer: ""),
        SheetSection(id: "electrical", title: "Electrical", answer: ""),
        SheetSection(id: "bodywork", title: "Bodywork", answer: ""),
        SheetSection(id: "additional", title: "Additional Notes", answer: ""),
    ]
    @State private var index = 0
    @State private var showSummary = false
    @StateObject private var recognizer = SpeechRecognizer()

    private let sectionColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(spacing: 12) {
            navigationPanel
            sectionCard
            recordButton
            if let errorMessage = recognizer.errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            controlsBox
        }
        .padding()
        .navigationTitle("Fill out sheet")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: recognizer.transcript) { newValue in
            guard recognizer.isListening else { return }
            sections[index].answer = newValue
        }
        .navigationDestination(isPresented: $showSummary) {
            SheetSummaryView(sections: sections)
        }
        .onDisappear {
            recognizer.stop()
        }
    }

    private var navigationPanel: some View {
        Panel {
            VStack(spacing: 10) {
                Text("Navigation Panel")
                    .font(.headline)
                    .frame(maxWidth: .infinity)

                LazyVGrid(columns: sectionColumns, spacing: 8) {
                    ForEach(Array(sections.enumerated()), id: \.element.id) { sectionIndex, section in
                        Button {
                            select(sectionIndex)
                        } label: {
                            Text(section.title)
                                .font(.caption)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .padding(4)
                                .background(
                                    sectionIndex == index ? Color.gray.opacity(0.55) : Color.gray.opacity(0.28),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                        .accessibilityAddTraits(sectionIndex == index ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var sectionCard: some View {
        Panel {
            VStack(spacing: 8) {
                Text(sections[index].title)
                    .font(.title2)
                    .frame(maxWidth: .infinity)

                TextEditor(text: $sections[index].answer)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var recordButton: some View {
        Button {
            recognizer.toggle()
        } label: {
            Circle()
                .strokeBorder(Color.primary, lineWidth: 2)
                .background {
                    Circle().fill(recognizer.isListening ? Color.primary.opacity(0.18) : Color.clear)
                }
                .frame(width: 72, height: 72)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recognizer.isListening ? "Stop" : "Listen")
    }

    private var controlsBox: some View {
        Panel {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Button("Redo", action: redo)
                        .frame(maxWidth: .infinity)
                    Button("Remove text", action: removeText)
                        .frame(maxWidth: .infinity)
                }
                HStack(spacing: 12) {
                    Button("Back", action: goBack)
                        .frame(maxWidth: .infinity)
                        .disabled(index == 0)
                    Button("Next", action: goNext)
                        .frame(maxWidth: .infinity)
                        .disabled(index == sections.count - 1)
                }
                Button("Finish", action: finish)
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity)
        }
    }

    private func select(_ newIndex: Int) {
        guard newIndex != index else { return }
        recognizer.stop()
        index = newIndex
    }

    private func redo() {
        recognizer.stop()
        sections[index].answer = ""
        recognizer.toggle()
    }

    private func removeText() {
        recognizer.stop()
        sections[index].answer = ""
    }

    private func goBack() {
        guard index > 0 else { return }
        recognizer.stop()
        index -= 1
    }

    private func goNext() {
        guard index + 1 < sections.count else { return }
        recognizer.stop()
        index += 1
    }

    private func finish() {
        recognizer.stop()
        showSummary = true
    }
}

private struct SheetSummaryView: View {
    let sections: [SheetSection]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(section.title)
                            .font(.headline)
                        Text(section.answer.isEmpty ? "—" : section.answer)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .navigationTitle("Finished")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct Panel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity)
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.primary.opacity(0.35), lineWidth: 1)
            }
    }
}
