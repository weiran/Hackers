import BackgroundTasks
import Data
import UserNotifications

enum ReplyAlerts {
    static let taskID = "com.weiranzhang.Hackers.replies"

    static func schedule(for name: String?) {
        let scheduler = BGTaskScheduler.shared
        scheduler.cancel(taskRequestWithIdentifier: taskID)
        guard name != nil else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? scheduler.submit(request)
    }

    static func request() async -> Bool {
        await (try? UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true
    }

    static func send(_ reply: InboxReply, username: String) async {
        let content = UNMutableNotificationContent()
        content.title = "\(reply.author) on \(reply.title)"
        content.body = String(reply.text.prefix(200))
        content.sound = .default
        content.threadIdentifier = "replies.\(username).\(reply.storyID)"
        content.userInfo = ["account": username, "story": reply.storyID, "reply": reply.id]
        let request = UNNotificationRequest(identifier: "reply.\(username).\(reply.id)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    static func clear(for username: String) {
        Task {
            let center = UNUserNotificationCenter.current()
            let ids = await center.deliveredNotifications().map(\.request.identifier)
            center.removeDeliveredNotifications(withIdentifiers: ids.filter { $0.hasPrefix("reply.\(username).") })
        }
    }
}

struct ReplyRoute: Equatable {
    let account: String
    let story: Int
    let reply: Int
}
