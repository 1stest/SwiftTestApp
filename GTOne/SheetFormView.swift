import SwiftUI
import UIKit

struct SheetFormView: View {
    @State private var sections: [SheetSection] = [
        SheetSection(id: "engine", title: "Engine", answer: "", usesNotes: true),
        SheetSection(id: "trans", title: "Trans/Running Gear", answer: "", usesNotes: true),
        SheetSection(id: "suspension", title: "Suspension & Steering", answer: "", usesNotes: true),
        SheetSection(
            id: "braking",
            title: "Braking",
            answer: "",
            checkTitles: [
                "Braking System",
                "Front Discs & Pads",
                "Rear Discs & Pads",
                "Hydraulics",
                "Handbrake",
            ]
        ),
        SheetSection(id: "tyres", title: "Tyres", answer: ""),
        SheetSection(id: "electrical", title: "Electrical", answer: "", usesNotes: true),
        SheetSection(id: "bodywork", title: "Bodywork", answer: "", usesNotes: true),
        SheetSection(id: "additional", title: "Additional Notes", answer: "", usesNotes: true),
    ]
    @State private var index = 0
    @State private var selectedNote: Int? = 0
    @State private var selectedCheck: Int?
    @State private var noteScrollID: UUID?
    @State private var showSummary = false
    @State private var expanded = false
    @State private var pressedID: String?
    @State private var clickDown = false
    @State private var openGeneration = 0
    @State private var keyboardOverlap: CGFloat = 0
    @FocusState private var editorFocused: Bool
    @StateObject private var recognizer = SpeechRecognizer()

    private let moveAnimation = Animation.easeInOut(duration: 0.28)

    private var inputActive: Bool {
        keyboardOverlap > 0 || recognizer.isListening
    }

    var body: some View {
        VStack(spacing: 12) {
            if inputActive {
                navigationTab
            } else {
                navigationPanel
            }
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
        .padding(.bottom, keyboardOverlap)
        .animation(moveAnimation, value: inputActive)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .navigationTitle("Fill out sheet")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: recognizer.transcript) { newValue in
            guard recognizer.isListening else { return }
            writeCurrentText(newValue)
        }
        .onChange(of: recognizer.isListening) { listening in
            if listening {
                dismissKeyboard()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            updateKeyboard(note)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { note in
            updateKeyboard(note)
        }
        .navigationDestination(isPresented: $showSummary) {
            SheetSummaryView(sections: sections)
        }
        .onDisappear {
            recognizer.stop()
        }
    }

    private var navigationTab: some View {
        Button(action: endInput) {
            Text("Navigation")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.35), lineWidth: 1)
        }
        .accessibilityHint("Stops typing or listening and shows the navigation panel")
    }

    private var navigationPanel: some View {
        Panel(fillsVertically: expanded) {
            VStack(spacing: 10) {
                ZStack {
                    Text(expanded ? sections[index].title : "Navigation Panel")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, expanded ? 64 : 0)
                        .transaction { $0.animation = nil }

                    if expanded {
                        HStack {
                            Button(action: collapse) {
                                HStack(spacing: 2) {
                                    Image(systemName: "chevron.left")
                                        .font(.caption.weight(.semibold))
                                    Text("Back")
                                        .font(.caption)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Back")
                            Spacer()
                        }
                    }
                }

                if expanded, sections[index].usesNotes {
                    noteList
                } else if expanded, sections[index].hasChecks {
                    checkList
                } else if expanded {
                    Spacer(minLength: 0)
                } else {
                    sectionGrid
                }
            }
            .frame(maxWidth: .infinity, maxHeight: expanded ? .infinity : nil)
        }
    }

    private var noteList: some View {
        VStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(sections[index].notes.enumerated()), id: \.element.id) { offset, note in
                            Button {
                                selectNote(offset)
                            } label: {
                                Text("Issue \(offset + 1)")
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(selectedNote == offset ? Color.gray.opacity(0.28) : Color.clear)
                            }
                            .buttonStyle(.plain)
                            .id(note.id)

                            if offset < sections[index].notes.count - 1 {
                                Divider()
                                    .padding(.horizontal, 36)
                            }
                        }
                    }
                    .padding(.trailing, 14)
                }
                .onChange(of: noteScrollID) { id in
                    guard let id else { return }
                    proxy.scrollTo(id, anchor: .bottom)
                }
            }

            HStack(spacing: 16) {
                Button("Add", action: addNote)
                    .buttonBorderShape(.capsule)
                Button("Remove", action: removeSelectedNote)
                    .buttonBorderShape(.capsule)
                    .disabled(selectedNote == nil)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxHeight: .infinity)
    }

    private var checkList: some View {
        VStack(spacing: 8) {
            ForEach(Array(sections[index].checks.enumerated()), id: \.element.id) { offset, check in
                Button {
                    selectCheck(offset)
                } label: {
                    Text(check.title)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            selectedCheck == offset ? Color.gray.opacity(0.55) : Color.gray.opacity(0.28),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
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

    private var sectionCard: some View {
        Panel(fillsVertically: true) {
            VStack(spacing: 8) {
                Text(sectionHeader)
                    .font(.title2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                TextEditor(text: editorText)
                    .focused($editorFocused)
                    .scrollDismissesKeyboard(.never)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var sectionHeader: String {
        if sections[index].usesNotes, let selectedNote {
            return "\(sections[index].title) - Issue \(selectedNote + 1)"
        }
        if sections[index].hasChecks, let selectedCheck, sections[index].checks.indices.contains(selectedCheck) {
            return sections[index].checks[selectedCheck].title
        }
        return sections[index].title
    }

    private var editorText: Binding<String> {
        Binding(
            get: { currentText() },
            set: { writeCurrentText($0) }
        )
    }

    private var recordButton: some View {
        Button {
            recognizer.toggle()
        } label: {
            Image(systemName: "mic.fill")
                .font(.title2)
                .frame(width: 64, height: 64)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(recognizer.isListening ? Color.primary.opacity(0.22) : Color.gray.opacity(0.22))
                )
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

    private func endInput() {
        dismissKeyboard()
        recognizer.stop()
    }

    private func dismissKeyboard() {
        editorFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func updateKeyboard(_ notification: Notification) {
        let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        let height: CGFloat
        if notification.name == UIResponder.keyboardWillHideNotification {
            height = 0
        } else if let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
            let window = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow)
            let screenHeight = window?.bounds.height ?? 0
            let homeInset = window?.safeAreaInsets.bottom ?? 0
            let covered = screenHeight - frame.origin.y
            height = max(0, covered - homeInset)
        } else {
            height = keyboardOverlap
        }
        withAnimation(.easeInOut(duration: duration)) {
            keyboardOverlap = height
        }
    }

    private func openSection(_ newIndex: Int) {
        recognizer.stop()
        index = newIndex
        if sections[newIndex].usesNotes {
            selectedNote = 0
            selectedCheck = nil
        } else if sections[newIndex].hasChecks {
            selectedNote = nil
            selectedCheck = 0
        } else {
            selectedNote = nil
            selectedCheck = nil
        }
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

    private func selectCheck(_ checkIndex: Int) {
        recognizer.stop()
        selectedCheck = checkIndex
    }

    private func selectNote(_ noteIndex: Int) {
        recognizer.stop()
        selectedNote = noteIndex
    }

    private func addNote() {
        guard sections[index].usesNotes else { return }
        recognizer.stop()
        var section = sections[index]
        let note = SheetNote()
        section.notes.append(note)
        sections[index] = section
        noteScrollID = note.id
    }

    private func removeSelectedNote() {
        guard sections[index].usesNotes, let noteIndex = selectedNote else { return }
        recognizer.stop()
        var section = sections[index]
        guard section.notes.indices.contains(noteIndex) else { return }
        if noteIndex < 3 {
            section.notes[noteIndex].text = ""
            sections[index] = section
            return
        }
        section.notes.remove(at: noteIndex)
        sections[index] = section
        selectedNote = min(noteIndex, section.notes.count - 1)
    }

    private func currentText() -> String {
        if sections[index].usesNotes {
            guard let selectedNote, sections[index].notes.indices.contains(selectedNote) else { return "" }
            return sections[index].notes[selectedNote].text
        }
        if sections[index].hasChecks {
            guard let selectedCheck, sections[index].checks.indices.contains(selectedCheck) else { return "" }
            return sections[index].checks[selectedCheck].text
        }
        return sections[index].answer
    }

    private func writeCurrentText(_ text: String) {
        var section = sections[index]
        if section.usesNotes {
            guard let selectedNote, section.notes.indices.contains(selectedNote) else { return }
            section.notes[selectedNote].text = text
            sections[index] = section
            return
        }
        if section.hasChecks {
            guard let selectedCheck, section.checks.indices.contains(selectedCheck) else { return }
            section.checks[selectedCheck].text = text
            sections[index] = section
            return
        }
        sections[index].answer = text
    }

    private func redo() {
        recognizer.stop()
        writeCurrentText("")
        recognizer.toggle()
    }

    private func removeText() {
        recognizer.stop()
        writeCurrentText("")
    }

    private func goBack() {
        guard index > 0 else { return }
        arrive(at: index - 1)
    }

    private func goNext() {
        guard index + 1 < sections.count else { return }
        arrive(at: index + 1)
    }

    private func arrive(at newIndex: Int) {
        recognizer.stop()
        index = newIndex
        if sections[newIndex].usesNotes {
            selectedNote = 0
            selectedCheck = nil
            return
        }
        selectedNote = nil
        selectedCheck = sections[newIndex].hasChecks ? 0 : nil
        guard expanded else { return }
        openGeneration += 1
        withAnimation(moveAnimation) {
            expanded = false
            clickDown = false
            pressedID = nil
        }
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
                    summaryBlock(section)
                }
            }
            .padding()
        }
        .navigationTitle("Finished")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func summaryBlock(_ section: SheetSection) -> some View {
        if section.usesNotes {
            let written = section.notes.enumerated().filter {
                !$0.element.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            if !written.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
                        .font(.headline)
                    ForEach(written, id: \.element.id) { offset, note in
                        Text("Issue \(offset + 1)")
                            .font(.subheadline)
                        Text(note.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if section.hasChecks {
            let written = section.checks.filter {
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            if !written.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
                        .font(.headline)
                    ForEach(written) { check in
                        Text(check.title)
                            .font(.subheadline)
                        Text(check.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(section.title)
                    .font(.headline)
                Text(section.answer.isEmpty ? "—" : section.answer)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
