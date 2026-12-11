import SwiftUI

struct MainMenuView: View {
    var body: some View {
        VStack(spacing: 16) {
            NavigationLink {
                SheetFormView()
            } label: {
                Text("Fill out sheet")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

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
    }
}
