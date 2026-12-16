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
        SheetSection(
            id: "tyres",
            title: "Tyres",
            answer: "",
            tyrePositions: ["N/S/F", "O/S/F", "N/S/R", "O/S/R"]
        ),
        SheetSection(id: "electrical", title: "Electrical", answer: "", usesNotes: true),
        SheetSection(id: "bodywork", title: "Bodywork", answer: "", usesNotes: true),
        SheetSection(id: "additional", title: "Additional Notes", answer: "", usesNotes: true),
    ]
    @State private var index = 0
    @State private var selectedNote: Int? = 0
    @State private var selectedCheck: Int?
    @State private var selectedTyre: Int?
    @State private var selectedTyreField: Int?
    @State private var tyreConfirmed = false
    @State private var showingRating = false
    @State private var confirmingRerate = false
    @State private var noteScrollID: UUID?
    @State private var showSummary = false
    @State private var isSubmitting = false
    @State private var submitError: String?
    @State private var savedSheetID: UUID?
    @State private var savedSections: [SheetSection]?
    @EnvironmentObject private var session: Session
    @State private var expanded = false
    @State private var pressedID: String?
    @State private var clickDown = false
    @State private var openGeneration = 0
    @FocusState private var editorFocused: Bool
    @FocusState private var focusedTyreCell: String?
    @StateObject private var recognizer = SpeechRecognizer()

    private let moveAnimation = Animation.easeInOut(duration: 0.28)

    private var isTyping: Bool {
        editorFocused || focusedTyreCell != nil
    }

    private var navigationCollapsed: Bool {
        isTyping || recognizer.isListening || tyreConfirmed
    }

    var body: some View {
        VStack(spacing: 12) {
            if navigationCollapsed {
                navigationTab
            } else {
                navigationPanel
            }
            sectionCard
            if focusedTyreCell == nil, recognizer.isListening || !isTyping {
                recordButton
            }
            if let errorMessage = recognizer.errorMessage ?? submitError {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if focusedTyreCell == nil {
                controlsBox
            }
        }
        .padding()
        .animation(moveAnimation, value: navigationCollapsed)
        .animation(moveAnimation, value: isTyping)
        .animation(moveAnimation, value: focusedTyreCell)
        .background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: dismissKeyboard)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(action: dismissKeyboard) {
                    Image(systemName: "keyboard.chevron.compact.down")
                }
                .accessibilityLabel("Hide keyboard")
            }
        }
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
        .navigationDestination(isPresented: $showSummary) {
            SheetSummaryView(
                token: session.accessToken ?? "",
                sheetID: savedSheetID,
                sections: savedSections ?? sections
            )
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
                        .padding(.horizontal, expanded ? 84 : 0)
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
                            if sections[index].hasTyres {
                                Button("Confirm", action: confirmTyreTable)
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if expanded, sections[index].usesNotes {
                    noteList
                } else if expanded, sections[index].hasChecks {
                    checkList
                } else if expanded, sections[index].hasTyres {
                    tyreList
                } else if expanded {
                    Spacer(minLength: 0)
                } else {
                    sectionGrid
                }
            }
            .frame(
                maxWidth: .infinity,
                minHeight: expanded ? 0 : nil,
                maxHeight: expanded ? .infinity : nil,
                alignment: .top
            )
        }
    }

    private var noteList: some View {
        VStack(spacing: 8) {
            Color.clear
                .frame(minHeight: 0, maxHeight: .infinity)
                .overlay {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(Array(sections[index].notes.enumerated()), id: \.element.id) { offset, note in
                                    Button {
                                        selectNote(offset)
                                    } label: {
                                        Text(SheetRating.labeled("Issue \(offset + 1)", rating: note.rating))
                                            .lineLimit(2)
                                            .minimumScaleFactor(0.8)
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
        .frame(minHeight: 0, maxHeight: .infinity)
    }

    private var checkList: some View {
        fittedScroll {
            VStack(spacing: 8) {
                ForEach(Array(sections[index].checks.enumerated()), id: \.element.id) { offset, check in
                    Button {
                        selectCheck(offset)
                    } label: {
                        Text(SheetRating.labeled(check.title, rating: check.rating))
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                selectedCheck == offset ? Color.gray.opacity(0.55) : Color.gray.opacity(0.28),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var tyreList: some View {
        fittedScroll {
            VStack(spacing: 8) {
                ForEach(Array(sections[index].tyres.enumerated()), id: \.element.id) { offset, tyre in
                    Button {
                        selectTyre(offset)
                    } label: {
                        Text(SheetRating.labeled(tyre.title, rating: tyre.rating))
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                selectedTyre == offset ? Color.gray.opacity(0.55) : Color.gray.opacity(0.28),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func fittedScroll<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        Color.clear
            .frame(minHeight: 0, maxHeight: .infinity)
            .overlay {
                ScrollView {
                    content()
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
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: dismissKeyboard)

                Color.clear
                    .frame(minHeight: 0, maxHeight: .infinity)
                    .overlay {
                        Group {
                            if showingRating {
                                ratingPanel
                            } else if sections[index].hasTyres {
                                tyreTable
                            } else {
                                TextEditor(text: editorText)
                                    .focused($editorFocused)
                                    .scrollDismissesKeyboard(.never)
                                    .scrollContentBackground(.hidden)
                                    .padding(4)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
            }
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        }
    }

    private var sectionHeader: String {
        let title = itemTitle
        if showingRating {
            return "Rating - \(title)"
        }
        return SheetRating.labeled(title, rating: currentRating)
    }

    private var itemTitle: String {
        if sections[index].usesNotes, let selectedNote {
            return "\(sections[index].title) - Issue \(selectedNote + 1)"
        }
        if sections[index].hasChecks, let selectedCheck, sections[index].checks.indices.contains(selectedCheck) {
            return sections[index].checks[selectedCheck].title
        }
        if sections[index].hasTyres, let selectedTyre, sections[index].tyres.indices.contains(selectedTyre) {
            return "Tyre - \(sections[index].tyres[selectedTyre].title)"
        }
        return sections[index].title
    }

    private var ratingPanel: some View {
        fittedScroll {
            Group {
                if confirmingRerate, let currentRating {
                    VStack(spacing: 20) {
                        Text("You rated this section as \(currentRating.name)")
                            .font(.title3)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                        Text("Would you like to rate it again?")
                            .font(.title3)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                        HStack(spacing: 28) {
                            ratingButton("Yes", wide: false) { confirmingRerate = false }
                            ratingButton("No", wide: false, action: closeRating)
                        }
                        .padding(.top, 8)
                    }
                } else {
                    VStack(spacing: 16) {
                        ForEach(SheetRating.allCases, id: \.self) { choice in
                            ratingButton(choice.name) { assignRating(choice) }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
    }

    private func ratingButton(_ title: String, wide: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(wide ? .title3 : .body)
                .frame(maxWidth: wide ? .infinity : nil)
                .frame(minWidth: wide ? nil : 96)
                .padding(.vertical, wide ? 14 : 10)
                .padding(.horizontal, wide ? 0 : 18)
                .background(Color.gray.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private var editorText: Binding<String> {
        Binding(
            get: { currentText() },
            set: { writeCurrentText($0) }
        )
    }

    private var tyreTable: some View {
        GeometryReader { proxy in
            let labelWidth = proxy.size.width / 3
            let valueWidth = proxy.size.width - labelWidth
            let cells = selectedTyreCells
            let rows = tyreRows(cells: cells, labelWidth: labelWidth, valueWidth: valueWidth)
            Group {
                if tyreConfirmed {
                    rows
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    ScrollView { rows }
                }
            }
        }
        .onChange(of: focusedTyreCell) { cellID in
            guard let cellID, let selectedTyre, sections[index].tyres.indices.contains(selectedTyre),
                  let field = sections[index].tyres[selectedTyre].cells.firstIndex(where: { $0.id == cellID })
            else { return }
            selectedTyreField = field
        }
    }

    private func tyreRows(cells: [TyreCell], labelWidth: CGFloat, valueWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            tyreRow(showsDivider: true, labelWidth: labelWidth, valueWidth: valueWidth) {
                Text(" ")
            } value: {
                Text("Tyre")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            ForEach(Array(cells.enumerated()), id: \.element.id) { offset, cell in
                tyreRow(showsDivider: offset < cells.count - 1, labelWidth: labelWidth, valueWidth: valueWidth) {
                    Text(cell.label)
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } value: {
                    TextField("", text: tyreCellText(field: offset), axis: .vertical)
                        .font(.subheadline)
                        .lineLimit(1...3)
                        .focused($focusedTyreCell, equals: cell.id)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(selectedTyreField == offset ? Color.gray.opacity(0.18) : Color.clear)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded {
                    selectTyreField(offset, cellID: cell.id)
                })
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.35), lineWidth: 1)
        }
    }

    private func tyreRow<Label: View, Value: View>(
        showsDivider: Bool,
        labelWidth: CGFloat,
        valueWidth: CGFloat,
        @ViewBuilder label: () -> Label,
        @ViewBuilder value: () -> Value
    ) -> some View {
        HStack(alignment: .top, spacing: 0) {
            label()
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .frame(minHeight: 40, alignment: .topLeading)
                .frame(width: labelWidth, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
            value()
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .frame(minHeight: 40, alignment: .topLeading)
                .frame(width: valueWidth, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.25))
                        .frame(width: 1)
                }
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle()
                    .fill(Color.primary.opacity(0.25))
                    .frame(height: 1)
            }
        }
    }

    private var selectedTyreCells: [TyreCell] {
        guard let selectedTyre, sections[index].tyres.indices.contains(selectedTyre) else { return [] }
        return sections[index].tyres[selectedTyre].cells
    }

    private func tyreCellText(field: Int) -> Binding<String> {
        Binding(
            get: {
                guard let selectedTyre, sections[index].tyres.indices.contains(selectedTyre),
                      sections[index].tyres[selectedTyre].cells.indices.contains(field) else { return "" }
                return sections[index].tyres[selectedTyre].cells[field].text
            },
            set: { newValue in
                guard let selectedTyre, sections[index].tyres.indices.contains(selectedTyre),
                      sections[index].tyres[selectedTyre].cells.indices.contains(field) else { return }
                sections[index].tyres[selectedTyre].cells[field].text = newValue
            }
        )
    }

    private var recordButton: some View {
        Button {
            if recognizer.isListening {
                recognizer.stop()
            } else {
                recognizer.start(base: currentText())
            }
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
                Button("Rating", action: toggleRating)
                    .frame(maxWidth: .infinity)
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
                Button(isSubmitting ? "Saving…" : "Finish", action: finish)
                    .disabled(isSubmitting)
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity)
        }
    }

    private func endInput() {
        tyreConfirmed = false
        dismissKeyboard()
        recognizer.stop()
    }

    private func confirmTyreTable() {
        dismissKeyboard()
        recognizer.stop()
        withAnimation(moveAnimation) {
            tyreConfirmed = true
        }
    }

    private func dismissKeyboard() {
        editorFocused = false
        focusedTyreCell = nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func openSection(_ newIndex: Int) {
        recognizer.stop()
        closeRating()
        tyreConfirmed = false
        index = newIndex
        if sections[newIndex].usesNotes {
            selectedNote = 0
            selectedCheck = nil
            selectedTyre = nil
            selectedTyreField = nil
        } else if sections[newIndex].hasChecks {
            selectedNote = nil
            selectedCheck = 0
            selectedTyre = nil
            selectedTyreField = nil
        } else if sections[newIndex].hasTyres {
            selectedNote = nil
            selectedCheck = nil
            selectedTyre = 0
            selectedTyreField = 0
        } else {
            selectedNote = nil
            selectedCheck = nil
            selectedTyre = nil
            selectedTyreField = nil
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
        tyreConfirmed = false
        openGeneration += 1
        withAnimation(moveAnimation) {
            expanded = false
            clickDown = false
            pressedID = nil
        }
    }

    private func selectCheck(_ checkIndex: Int) {
        recognizer.stop()
        closeRating()
        selectedCheck = checkIndex
    }

    private func selectTyre(_ tyreIndex: Int) {
        recognizer.stop()
        closeRating()
        focusedTyreCell = nil
        selectedTyre = tyreIndex
        selectedTyreField = 0
    }

    private func selectTyreField(_ fieldIndex: Int, cellID: String) {
        selectedTyreField = fieldIndex
        focusedTyreCell = cellID
    }

    private func selectNote(_ noteIndex: Int) {
        recognizer.stop()
        closeRating()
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
        closeRating()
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
        if sections[index].hasTyres {
            guard let selectedTyre, sections[index].tyres.indices.contains(selectedTyre) else { return "" }
            let field = selectedTyreField ?? 0
            guard sections[index].tyres[selectedTyre].cells.indices.contains(field) else { return "" }
            return sections[index].tyres[selectedTyre].cells[field].text
        }
        return sections[index].answer
    }

    private var currentRating: SheetRating? {
        if sections[index].usesNotes {
            guard let selectedNote, sections[index].notes.indices.contains(selectedNote) else { return nil }
            return sections[index].notes[selectedNote].rating
        }
        if sections[index].hasChecks {
            guard let selectedCheck, sections[index].checks.indices.contains(selectedCheck) else { return nil }
            return sections[index].checks[selectedCheck].rating
        }
        if sections[index].hasTyres {
            guard let selectedTyre, sections[index].tyres.indices.contains(selectedTyre) else { return nil }
            return sections[index].tyres[selectedTyre].rating
        }
        return nil
    }

    private func assignRating(_ rating: SheetRating) {
        var section = sections[index]
        if section.usesNotes {
            guard let selectedNote, section.notes.indices.contains(selectedNote) else { return }
            section.notes[selectedNote].rating = rating
        } else if section.hasChecks {
            guard let selectedCheck, section.checks.indices.contains(selectedCheck) else { return }
            section.checks[selectedCheck].rating = rating
        } else if section.hasTyres {
            guard let selectedTyre, section.tyres.indices.contains(selectedTyre) else { return }
            section.tyres[selectedTyre].rating = rating
        } else {
            return
        }
        sections[index] = section
        closeRating()
    }

    private func toggleRating() {
        dismissKeyboard()
        if showingRating {
            closeRating()
            return
        }
        confirmingRerate = currentRating != nil
        showingRating = true
    }

    private func closeRating() {
        showingRating = false
        confirmingRerate = false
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
        if section.hasTyres {
            guard let selectedTyre, section.tyres.indices.contains(selectedTyre) else { return }
            let field = selectedTyreField ?? 0
            guard section.tyres[selectedTyre].cells.indices.contains(field) else { return }
            section.tyres[selectedTyre].cells[field].text = text
            sections[index] = section
            return
        }
        sections[index].answer = text
    }

    private func redo() {
        recognizer.stop()
        writeCurrentText("")
        recognizer.start(base: "")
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
        closeRating()
        tyreConfirmed = false
        index = newIndex
        if sections[newIndex].usesNotes {
            selectedNote = 0
            selectedCheck = nil
            selectedTyre = nil
            selectedTyreField = nil
            return
        }
        selectedNote = nil
        selectedTyre = nil
        selectedTyreField = nil
        if sections[newIndex].hasChecks {
            selectedCheck = 0
        } else if sections[newIndex].hasTyres {
            selectedTyre = 0
            selectedTyreField = 0
            selectedCheck = nil
        } else {
            selectedCheck = nil
        }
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
        submitError = nil
        guard let token = session.accessToken else {
            submitError = "Sign in again."
            return
        }
        isSubmitting = true
        let snapshot = sections
        Task {
            do {
                let saved = try await SheetStore.submit(snapshot, token: token)
                savedSheetID = saved.id
                savedSections = saved.cleaned
                showSummary = true
            } catch {
                submitError = error.localizedDescription
            }
            isSubmitting = false
        }
    }
}

struct SheetSummaryView: View {
    let token: String
    let sheetID: UUID?
    @State var sections: [SheetSection]
    @State private var status: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let sheetID {
                    Text(sheetID.uuidString)
                        .font(.footnote)
                        .textSelection(.enabled)
                    Text("Use this id on the editing website. Refresh after it is saved there.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let status {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                ForEach(sections) { section in
                    summaryBlock(section)
                }
            }
            .padding()
        }
        .navigationTitle("Finished")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Refresh", action: refresh)
                .disabled(sheetID == nil)
        }
    }

    private func refresh() {
        guard let sheetID else { return }
        status = nil
        Task {
            do {
                sections = try await SheetStore.fetch(id: sheetID, token: token).cleaned
            } catch {
                status = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private func summaryBlock(_ section: SheetSection) -> some View {
        if section.usesNotes {
            let written = section.notes.enumerated().filter {
                $0.element.rating != nil || !$0.element.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            if !written.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
                        .font(.headline)
                    ForEach(written, id: \.element.id) { offset, note in
                        Text(SheetRating.labeled("Issue \(offset + 1)", rating: note.rating))
                            .font(.subheadline)
                        if !note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(note.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if section.hasChecks {
            let written = section.checks.filter {
                $0.rating != nil || !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            if !written.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
                        .font(.headline)
                    ForEach(written) { check in
                        Text(SheetRating.labeled(check.title, rating: check.rating))
                            .font(.subheadline)
                        if !check.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(check.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if section.hasTyres {
            let hasContent = section.tyres.contains { position in
                position.rating != nil || position.cells.contains {
                    !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
            }
            if hasContent {
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
                        .font(.headline)
                    ForEach(section.tyres) { position in
                        let cells = position.cells.filter {
                            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        }
                        if position.rating != nil || !cells.isEmpty {
                            Text(SheetRating.labeled("Tyre - \(position.title)", rating: position.rating))
                                .font(.subheadline.weight(.semibold))
                            ForEach(cells) { cell in
                                Text(cell.label)
                                    .font(.subheadline)
                                Text(cell.text)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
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
            .frame(
                maxWidth: .infinity,
                minHeight: fillsVertically ? 0 : nil,
                maxHeight: fillsVertically ? .infinity : nil,
                alignment: .top
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.primary.opacity(0.35), lineWidth: 1)
            }
    }
}
