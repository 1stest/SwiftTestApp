import Foundation
import MessageUI
import UIKit

nonisolated enum SheetRating: String, CaseIterable, Hashable, Codable {
    case high = "(h)"
    case medium = "(m)"
    case low = "(l)"

    var name: String {
        switch self {
        case .high: "High"
        case .medium: "Medium"
        case .low: "Low"
        }
    }

    static func labeled(_ title: String, rating: SheetRating?) -> String {
        guard let rating else { return title }
        return "\(title) \(rating.rawValue)"
    }
}

nonisolated struct SheetNote: Identifiable, Codable {
    let id: UUID
    var text: String
    var rating: SheetRating? = nil

    init(text: String = "") {
        id = UUID()
        self.text = text
    }
}

nonisolated struct SheetCheck: Identifiable, Codable {
    let id: String
    let title: String
    var text: String
    var rating: SheetRating? = nil
}

nonisolated struct TyreCell: Identifiable, Codable {
    let id: String
    let label: String
    var text: String
}

nonisolated struct TyrePosition: Identifiable, Codable {
    static let fieldLabels = ["In", "Mid", "Out", "Date", "Make / Size & Speed-Rating", "Report"]

    let id: String
    let title: String
    var cells: [TyreCell]
    var rating: SheetRating? = nil

    init(title: String) {
        id = title
        self.title = title
        cells = Self.fieldLabels.map { label in
            TyreCell(id: "\(title)-\(label)", label: label, text: "")
        }
    }
}

nonisolated struct SheetSection: Identifiable, Codable {
    let id: String
    let title: String
    var answer: String
    var usesNotes: Bool
    var notes: [SheetNote]
    var checks: [SheetCheck]
    var tyres: [TyrePosition]

    var hasChecks: Bool { !checks.isEmpty }
    var hasTyres: Bool { !tyres.isEmpty }

    init(
        id: String,
        title: String,
        answer: String,
        usesNotes: Bool = false,
        checkTitles: [String] = [],
        tyrePositions: [String] = []
    ) {
        self.id = id
        self.title = title
        self.answer = answer
        self.usesNotes = usesNotes
        notes = usesNotes ? [SheetNote(), SheetNote(), SheetNote()] : []
        checks = checkTitles.map { SheetCheck(id: $0, title: $0, text: "") }
        tyres = tyrePositions.map(TyrePosition.init)
    }
}

enum SheetFile {
    static let fileName = "GTOne-sheet.csv"
    static let subject = "GTOne sheet"

    static func send(sections: [SheetSection]) throws {
        let url = try writeTemporaryFile(for: sections)
        guard let presenter = topPresenter() else {
            throw SheetFileError.unavailable
        }

        if MFMailComposeViewController.canSendMail() {
            try MailPresenter.shared.present(fileURL: url, from: presenter)
        } else {
            let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            presenter.present(activity, animated: true)
        }
    }

    private static func writeTemporaryFile(for sections: [SheetSection]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try csv(for: sections).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func csv(for sections: [SheetSection]) -> String {
        let rows = sections.map { section in
            "\(field(section.title)),\(field(section.answer))"
        }
        return (["Title,Details"] + rows).joined(separator: "\n")
    }

    private static func field(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    private static func topPresenter() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

enum SheetFileError: Error {
    case unavailable
}

@MainActor
final class MailPresenter: NSObject, MFMailComposeViewControllerDelegate {
    static let shared = MailPresenter()

    func present(fileURL: URL, from presenter: UIViewController) throws {
        let data = try Data(contentsOf: fileURL)
        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = self
        composer.setSubject(SheetFile.subject)
        composer.addAttachmentData(data, mimeType: "text/csv", fileName: fileURL.lastPathComponent)
        presenter.present(composer, animated: true)
    }

    nonisolated func mailComposeController(
        _ controller: MFMailComposeViewController,
        didFinishWith result: MFMailComposeResult,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            controller.dismiss(animated: true)
        }
    }
}
