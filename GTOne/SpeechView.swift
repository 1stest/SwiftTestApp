import SwiftUI

struct SpeechView: View {
    @StateObject private var recognizer = SpeechRecognizer()

    var body: some View {
        VStack(spacing: 16) {
            Text(recognizer.transcript.isEmpty ? "Recognized words will appear here." : recognizer.transcript)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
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

            Spacer()
        }
        .padding()
        .navigationTitle("Speech to text")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            recognizer.stop()
        }
    }
}
