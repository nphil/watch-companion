import AppCore
import Foundation
import ScreenData

/// Made-up notifications, for looking around and for pictures.
@MainActor
enum SampleNotices {
    static func model(_ state: SampleWatch.State, now: Date) -> NoticesModel {
        let page = Show.asked.page
        guard page != "notificationsnew" else { return NoticesModel(mode: .chosen, board: NoticeBoard(), isSetUp: false) }
        var board = NoticeBoard()
        board.set(.never, for: "org.example.game")
        // Minutes ago, app, title, text, kind.
        let all: [(Double, String, String, String, NoticeKind)] = [
            (1560, "Shop", "Winter sale", "Up to 40% off, only today", .offer),
            (1500, "Bank", "Card payment", "$18.40 at the bakery", .money),
            (320, "Game", "Your city misses you", "Come back and collect your gold", .offer),
            (290, "Photos", "Mia liked your photo", "", .social),
            (241, "Mail", "Newsletter", "Ten recipes for the holidays", .offer),
            (190, "Calendar", "Dentist", "Tomorrow at 9:00", .plan),
            (152, "News", "Snow expected on Saturday", "What to know before you travel", .news),
            (118, "Parcel", "Out for delivery", "Arrives between 1 and 3 PM", .delivery),
            (64, "Shop", "Still thinking about it?", "Your basket is waiting", .offer),
            (41, "Bank", "Sign in", "Your code is 482913", .code),
            (22, "Chat", "Anna", "Are we still on for tonight?", .message),
            (6, "Home", "Garage door", "Open for 20 minutes", .alarm),
        ]
        for (minutes, app, title, text, kind) in all {
            let time = now - minutes * 60
            let notice = PhoneNotice(app: "org.example.\(app.lowercased())", appName: app, title: title, text: text, time: time)
            _ = board.take(notice, kind: kind, now: time)
        }
        return NoticesModel(mode: state == .fresh ? .all : .chosen, board: board, isSetUp: true)
    }
}
