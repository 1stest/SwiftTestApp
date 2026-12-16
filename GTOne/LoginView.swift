import SwiftUI

struct LoginView: View {
    @StateObject private var session = Session()
    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var isLoggedIn = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Log in")
                    .font(.largeTitle)

                TextField("Email", text: $email)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.emailAddress)
                    .textContentType(.username)

                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.password)

                if let errorMessage = session.errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button(isWorking ? "Signing in…" : "Log in") {
                    isWorking = true
                    Task {
                        isLoggedIn = await session.signIn(email: email, password: password)
                        isWorking = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isWorking)
            }
            .padding()
            .navigationDestination(isPresented: $isLoggedIn) {
                MainMenuView()
            }
        }
        .environmentObject(session)
    }
}
