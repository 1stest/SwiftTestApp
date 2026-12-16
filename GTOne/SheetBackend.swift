import Foundation

nonisolated enum SupabaseConfig {
    static let url = URL(string: "https://jrffddxzaiseucsquqfy.supabase.co")!

    /// Public anon key from Project Settings, API. Set SUPABASE_ANON_KEY on the GTOne target.
    static var anonKey: String {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_ANON_KEY") as? String ?? ""
        return key.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
final class Session: ObservableObject {
    @Published private(set) var accessToken: String?
    @Published var errorMessage: String?

    func signIn(email: String, password: String) async -> Bool {
        errorMessage = nil
        guard !SupabaseConfig.anonKey.isEmpty else {
            errorMessage = "Add the anon key in the GTOne target build setting SUPABASE_ANON_KEY."
            return false
        }
        do {
            accessToken = try await SheetStore.signIn(email: email, password: password)
            return true
        } catch {
            accessToken = nil
            errorMessage = error.localizedDescription
            return false
        }
    }
}

nonisolated enum SheetStore {
    nonisolated struct SavedSheet: Decodable, Sendable {
        let id: UUID
        let cleaned: [SheetSection]
    }

    nonisolated struct ExternalData: Decodable, Sendable {
        let configured: Bool
        let items: [String]
    }

    static func signIn(email: String, password: String) async throws -> String {
        struct Body: Encodable {
            let email: String
            let password: String
        }
        struct Reply: Decodable {
            let accessToken: String

            enum CodingKeys: String, CodingKey {
                case accessToken = "access_token"
            }
        }
        var request = URLRequest(url: SupabaseConfig.url.appending(path: "auth/v1/token").appending(queryItems: [
            URLQueryItem(name: "grant_type", value: "password"),
        ]))
        request.httpMethod = "POST"
        applyPublicHeaders(to: &request)
        request.httpBody = try JSONEncoder().encode(Body(email: email, password: password))
        let reply: Reply = try await send(request)
        return reply.accessToken
    }

    static func submit(_ sections: [SheetSection], token: String) async throws -> SavedSheet {
        struct Body: Encodable {
            let original: [SheetSection]
        }
        var request = URLRequest(url: SupabaseConfig.url.appending(path: "rest/v1/sheets"))
        request.httpMethod = "POST"
        applyUserHeaders(to: &request, token: token)
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.setValue("application/vnd.pgrst.object+json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(Body(original: sections))
        return try await send(request)
    }

    static func fetch(id: UUID, token: String) async throws -> SavedSheet {
        var components = URLComponents(url: SupabaseConfig.url.appending(path: "rest/v1/sheets"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(id.uuidString)"),
            URLQueryItem(name: "select", value: "id,cleaned"),
        ]
        var request = URLRequest(url: components.url!)
        applyUserHeaders(to: &request, token: token)
        request.setValue("application/vnd.pgrst.object+json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    static func externalData(token: String) async throws -> ExternalData {
        var request = URLRequest(url: SupabaseConfig.url.appending(path: "functions/v1/external-data"))
        applyUserHeaders(to: &request, token: token)
        return try await send(request)
    }

    private static func applyPublicHeaders(to request: inout URLRequest) {
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
    }

    private static func applyUserHeaders(to request: inout URLRequest, token: String) {
        applyPublicHeaders(to: &request)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }

    private static func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(Failure.self, from: data))?.text
            throw SheetStoreError.server(message ?? "The request failed (\(status)).")
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw SheetStoreError.server("The saved sheet could not be read.")
        }
    }
}

private nonisolated struct Failure: Decodable {
    let message: String?
    let errorDescription: String?
    let msg: String?

    var text: String? {
        message ?? errorDescription ?? msg
    }

    enum CodingKeys: String, CodingKey {
        case message
        case errorDescription = "error_description"
        case msg
    }
}

private nonisolated enum SheetStoreError: LocalizedError {
    case server(String)

    var errorDescription: String? {
        switch self {
        case .server(let message): message
        }
    }
}
