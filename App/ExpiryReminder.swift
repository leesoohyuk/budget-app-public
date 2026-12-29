import Foundation
import UserNotifications

/// 무료 계정으로 설치한 앱은 7일 뒤 열리지 않는다. 자동 갱신이 안 됐을 때를 대비해 미리 알린다.
enum ExpiryReminder {
    struct Plan: Equatable {
        var id: String
        var date: Date
        var body: String
    }

    static let ids = ["expiry-2", "expiry-1"]

    static func plans(expiration: Date, now: Date, calendar: Calendar = .current) -> [Plan] {
        [2, 1].compactMap { days in
            guard var date = calendar.date(byAdding: .day, value: -days, to: expiration) else { return nil }
            // 한밤중에 울리지 않도록 전날 저녁 9시로 당긴다.
            if calendar.component(.hour, from: date) < 9 {
                let day = calendar.startOfDay(for: date)
                date = calendar.date(byAdding: .hour, value: -3, to: day) ?? date
            }
            guard date > now else { return nil }
            return Plan(id: "expiry-\(days)", date: date,
                        body: "\(text(expiration))에 만료됩니다. PC를 켜고 아이폰을 같은 Wi-Fi에 연결해 주세요. 이미 갱신했다면 가계부를 한 번 열어 주세요.")
        }
    }

    static func text(_ date: Date) -> String {
        date.formatted(.dateTime.month().day().hour().minute().locale(Locale(identifier: "ko_KR")))
    }

    /// 만료까지 이틀이 안 남았으면 홈 화면에도 보여 준다.
    static func isSoon(_ expiration: Date?, now: Date) -> Bool {
        expiration.map { $0.timeIntervalSince(now) < 2 * 86_400 } ?? false
    }

    /// 앱을 열거나 결제를 기록할 때마다 불러서, 갱신된 만료일로 알림을 다시 맞춘다. 다음 알림 시각과, 넣지 못했으면 그 이유를 돌려준다.
    @discardableResult
    static func schedule(expiration: Date? = InstallInfo.current.expiration, now: Date = Date()) async -> (next: Date?, problem: String?) {
        let center = UNUserNotificationCenter.current()
        // 권한 확인 호출은 답이 오래 안 올 때가 있어 쓰지 않는다. 권한이 없으면 아래에서 넣기가 실패한다.
        guard let expiration else { return (nil, nil) }
        var problem: String?
        let plans = plans(expiration: expiration, now: now)
        // 같은 이름으로 넣으면 바뀌므로 먼저 지우지 않는다. 지우고 넣으면 동시에 두 번 불렸을 때 서로 지운다.
        center.removePendingNotificationRequests(withIdentifiers: ids.filter { id in !plans.contains { $0.id == id } })
        for plan in plans {
            let content = UNMutableNotificationContent()
            content.title = "가계부 앱을 갱신해 주세요"
            content.body = plan.body
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: plan.date)
            do {
                try await center.add(UNNotificationRequest(
                    identifier: plan.id, content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            } catch { problem = error.localizedDescription }
        }
        let next = await center.pendingNotificationRequests().filter { ids.contains($0.identifier) }
            .compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }.min()
        return (next, problem)
    }
}
