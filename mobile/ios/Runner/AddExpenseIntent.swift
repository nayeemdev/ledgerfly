import AppIntents
import UIKit

/// "Add an expense in LedgerFly" from Siri, Spotlight, Shortcuts or the Action Button.
/// It opens the app on the quick add screen with whatever was said already filled in.
@available(iOS 16.0, *)
struct AddExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Add expense"
    static let description = IntentDescription("Open LedgerFly with a new expense filled in.")
    static let openAppWhenRun = true

    @Parameter(title: "Amount")
    var amount: Double?

    @Parameter(title: "What for")
    var note: String?

    @MainActor
    func perform() async throws -> some IntentResult {
        var components = URLComponents(string: "ledgerfly://app/new")!
        components.queryItems = [URLQueryItem(name: "type", value: "withdrawal")]
        if let amount, amount > 0 {
            components.queryItems?.append(URLQueryItem(name: "amount", value: String(format: "%.2f", amount)))
        }
        if let note, !note.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "title", value: note))
        }
        if let url = components.url {
            await UIApplication.shared.open(url)
        }
        return .result()
    }
}

/// "Add bank message" for Shortcuts automations. It runs without opening the app, which reads the waiting messages the
/// next time it opens (review_queue.dart).
@available(iOS 16.0, *)
struct AddBankMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Add bank message"
    static let description = IntentDescription("Find a payment in a message and keep it in LedgerFly for you to review.")
    static let openAppWhenRun = false

    private static let key = "incoming_messages"

    @Parameter(title: "Message")
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let defaults = UserDefaults(suiteName: "group.com.nayeemdev.ledgerfly"), defaults.bool(forKey: "signed_in") else {
            throw AddBankMessageError.signedOut
        }
        let stored = defaults.string(forKey: Self.key) ?? "[]"
        var waiting = try JSONSerialization.jsonObject(with: Data(stored.utf8)) as? [[String: String]] ?? []
        waiting.append(["text": message, "received_at": ISO8601DateFormatter().string(from: Date())])
        defaults.set(String(decoding: try JSONSerialization.data(withJSONObject: waiting), as: UTF8.self), forKey: Self.key)
        return .result()
    }
}

@available(iOS 16.0, *)
enum AddBankMessageError: Error, CustomLocalizedStringResourceConvertible {
    case signedOut

    var localizedStringResource: LocalizedStringResource { "Open LedgerFly and sign in first." }
}

@available(iOS 16.0, *)
struct LedgerFlyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddExpenseIntent(),
            phrases: [
                "Add an expense in \(.applicationName)",
                "Log spending in \(.applicationName)",
                "New \(.applicationName) expense",
            ],
            shortTitle: "Add expense",
            systemImageName: "plus.circle"
        )
    }
}
