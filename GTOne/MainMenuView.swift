import SwiftUI

struct MainMenuView: View {
    @EnvironmentObject private var session: Session
    @State private var sheetIDText = ""
    @State private var openError: String?
    @State private var openedSheet: SheetStore.SavedSheet?
    @State private var showOpenedSheet = false
    @State private var isOpening = false

    var body: some View {
        VStack(spacing: 16) {
            NavigationLink {
                SheetFormView()
            } label: {
                Text("Fill out sheet")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            TextField("Saved sheet id", text: $sheetIDText)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Button(isOpening ? "Opening…" : "Open saved sheet") {
                openSavedSheet()
            }
            .buttonStyle(.bordered)
            .disabled(isOpening)

            if let openError {
                Text(openError)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            NavigationLink {
                SpeechView()
            } label: {
                Text("Speech to text")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            NavigationLink {
                TextDemoView()
            } label: {
                Text("Text demo")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .navigationTitle("Main")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showOpenedSheet) {
            if let openedSheet {
                SheetSummaryView(token: session.accessToken ?? "", sheetID: openedSheet.id, sections: openedSheet.cleaned)
            }
        }
    }

    private func openSavedSheet() {
        guard let id = UUID(uuidString: sheetIDText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            openError = "That sheet id is not valid."
            return
        }
        guard let token = session.accessToken else {
            openError = "Sign in again."
            return
        }
        openError = nil
        isOpening = true
        Task {
            do {
                openedSheet = try await SheetStore.fetch(id: id, token: token)
                showOpenedSheet = true
            } catch {
                openError = error.localizedDescription
            }
            isOpening = false
        }
    }
}
