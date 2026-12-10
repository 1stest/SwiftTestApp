import SwiftUI

struct LoginView: View {
    @State private var username = ""
    @State private var password = ""
    @State private var showError = false
    @State private var isLoggedIn = false

    private let expectedUsername = "Zach"
    private let expectedPassword = "123"

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Log in")
                    .font(.largeTitle)

                TextField("Username", text: $username)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder)

                if showError {
                    Text("Wrong username or password.")
                        .foregroundStyle(.red)
                }

                Button("Log in") {
                    let typedName = username.trimmingCharacters(in: .whitespacesAndNewlines)
                    if typedName == expectedUsername && password == expectedPassword {
                        showError = false
                        isLoggedIn = true
                    } else {
                        showError = true
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .navigationDestination(isPresented: $isLoggedIn) {
                HelloView()
            }
        }
    }
}

struct HelloView: View {
    var body: some View {
        Text("hello world!")
            .font(.largeTitle)
    }
}
