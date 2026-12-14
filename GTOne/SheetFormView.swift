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
    @State private var expanded = false
    @State private var pressedID: String?
    @State private var clickDown = false
    @State private var openGeneration = 0
    @Namespace private var sectionMove
    @StateObject private var recognizer = SpeechRecognizer()

    private let moveAnimation = Animation.easeInOut(duration: 0.28)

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
        Panel(fillsVertically: expanded) {
            VStack(spacing: 10) {
                Text("Navigation Panel")
                    .font(.headline)
                    .frame(maxWidth: .infinity)

                ZStack {
                    if expanded {
                        expandedNavigation
                    } else {
                        sectionGrid
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: expanded ? .infinity : nil)
            }
        }
    }

    private var sectionGrid: some View {
        VStack(spacing: 8) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { column in
                        sectionButton(row * 4 + column)
                    }
                }
            }
        }
        .transition(.opacity)
    }

    private func sectionButton(_ sectionIndex: Int) -> some View {
        let section = sections[sectionIndex]
        return Button {
            openSection(sectionIndex)
        } label: {
            Text(section.title)
                .font(.caption)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .matchedGeometryEffect(id: section.id, in: sectionMove)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    sectionIndex == index ? Color.gray.opacity(0.55) : Color.gray.opacity(0.28),
                    in: RoundedRectangle(cornerRadius: 6)
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .scaleEffect(pressedID == section.id && clickDown ? 0.92 : 1)
        .accessibilityAddTraits(sectionIndex == index ? .isSelected : [])
    }

    private var expandedNavigation: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.35), lineWidth: 1)

            Text(sections[index].title)
                .font(.title3)
                .multilineTextAlignment(.center)
                .matchedGeometryEffect(id: sections[index].id, in: sectionMove)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 16)
                .padding(.horizontal, 56)

            Button(action: collapse) {
                HStack(spacing: 2) {
                    Image(systemName: "chevron.left")
                        .font(.caption.weight(.semibold))
                    Text("Back")
                        .font(.caption)
                }
                .padding(8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sectionCard: some View {
        Panel(fillsVertically: true) {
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

    private func openSection(_ newIndex: Int) {
        recognizer.stop()
        index = newIndex
        let id = sections[newIndex].id
        pressedID = id
        openGeneration += 1
        let generation = openGeneration
        withAnimation(.easeInOut(duration: 0.08)) {
            clickDown = true
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard generation == openGeneration, !expanded else { return }
            withAnimation(moveAnimation) {
                clickDown = false
                expanded = true
            }
        }
    }

    private func collapse() {
        recognizer.stop()
        openGeneration += 1
        withAnimation(moveAnimation) {
            expanded = false
            clickDown = false
            pressedID = nil
        }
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
    var fillsVertically = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: fillsVertically ? .infinity : nil)
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.primary.opacity(0.35), lineWidth: 1)
            }
    }
}
