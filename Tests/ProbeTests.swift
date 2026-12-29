import XCTest
@testable import Budget

final class ProbeTests: XCTestCase {
    func testReadsInstallProfile() {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
        <key>ExpirationDate</key><date>2027-01-05T00:00:00Z</date>
        <key>Entitlements</key><dict><key>com.apple.security.application-groups</key>
        <array><string>group.com.mybudget.shared.TEAM</string></array></dict></dict></plist>
        """
        let info = InstallInfo.parse(Data([0x30, 0x80, 0xFF]) + Data(plist.utf8) + Data([0, 0xFF]))
        XCTAssertEqual(info.groups, ["group.com.mybudget.shared.TEAM"])
        XCTAssertEqual(info.expiration, ISO8601DateFormatter().date(from: "2027-01-05T00:00:00Z"))
        XCTAssertNil(InstallInfo.parse(Data([1, 2, 3])).expiration)
    }

    func testExpiryReminderTimes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        func at(_ day: Int, _ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))!
        }
        func dates(_ expiration: Date, _ now: Date) -> [Date] {
            ExpiryReminder.plans(expiration: expiration, now: now, calendar: calendar).map(\.date)
        }
        XCTAssertEqual(dates(at(10, 14), at(3, 14)), [at(8, 14), at(9, 14)])
        XCTAssertEqual(dates(at(10, 3), at(3, 3)), [at(7, 21), at(8, 21)], "새벽이면 전날 저녁으로")
        XCTAssertEqual(dates(at(10, 14), at(8, 15)), [at(9, 14)], "지난 알림은 만들지 않는다")
        XCTAssertEqual(dates(at(10, 14), at(10, 15)), [])
        XCTAssertTrue(ExpiryReminder.isSoon(at(10, 14), now: at(8, 15)))
        XCTAssertFalse(ExpiryReminder.isSoon(at(10, 14), now: at(8, 13)))
        XCTAssertFalse(ExpiryReminder.isSoon(nil, now: at(8, 13)))
    }

    func testVerificationCodeIsNotKept() {
        XCTAssertEqual(PaymentParser.masked("인증번호 123456 입력"), "인증번호 •••••• 입력")
    }

    func testRenamedGroupComesFirst() {
        let base = SharedFolder.baseName
        XCTAssertEqual(SharedFolder.candidates(profile: ["group.other", base + ".TEAM"], alt: [base]),
                       [base + ".TEAM", base])
    }

    func testAppAndWidgetFolderExists() {
        XCTAssertNotNil(SharedFolder.url)
    }
}
