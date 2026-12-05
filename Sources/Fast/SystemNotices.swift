import AppKit
import UserNotifications

/// The Mac's Notification Center: what macOS allows Arc, and its question.
@MainActor
final class SystemNotices: ObservableObject {
    static let shared = SystemNotices()
    /// What macOS allowed the last time Arc looked.
    @Published private(set) var permission: Permission = .unasked

    func refresh() async { permission = await permission() }

    enum Permission: String { case unasked, allowed, denied }

    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    /// What macOS allows, read without asking.
    func permission() async -> Permission {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .allowed
        case .denied: return .denied
        default: return .unasked
        }
    }

    func ask() async { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }

    /// System Settings › Notifications, where only the person can turn them on again.
    func openSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }
}
