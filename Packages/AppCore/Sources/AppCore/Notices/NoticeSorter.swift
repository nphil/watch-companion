import Foundation

/// What can be told about a notification without a language model.
public enum NoticeSorter {
    /// Its kind where there is no doubt.
    public static func known(_ notice: PhoneNotice) -> NoticeKind? {
        if hasCode(notice) { return .code }
        // A messenger that names a person: that one wrote.
        if notice.sender != nil, usual[notice.app] == .message { return .message }
        if always.contains(notice.app) { return usual[notice.app] }
        return nil
    }

    /// The best guess where no model can be asked. Nil: no idea.
    public static func guess(_ notice: PhoneNotice) -> NoticeKind? {
        known(notice) ?? (notice.sender != nil ? .message : usual[notice.app])
    }

    /// A word for a code beside four to eight digits, or two groups of three.
    static func hasCode(_ notice: PhoneNotice) -> Bool {
        let all = [notice.title, notice.subtitle, notice.text].joined(separator: " ")
        guard all.contains(#/(?i)\b(code|passcode|otp|pin|verification|verify|one[- ]time|2fa)\b/#) else { return false }
        // Neither an amount, a time, a date nor a share of a longer number.
        return all.contains(#/(?:^|[^\dA-Za-z$€£.,:/-])(?:\d{4,8}|\d{3}[ -]\d{3}|[A-Z]-?\d{4,8})(?![\d%]|[.,:/-]\d)/#)
    }

    /// These apps send one kind only.
    private static let always: Set<String> = [
        "com.apple.mobilecal", "com.apple.reminders", "com.apple.weather", "com.apple.Home", "com.apple.news",
        "com.ups.UPSiPhone", "com.fedex.FedEx-Mobile", "com.usps.uspsmobile",
    ]

    /// What an app's notifications mostly are.
    private static let usual: [String: NoticeKind] = [
        "com.apple.MobileSMS": .message, "com.apple.mobilephone": .message, "com.apple.facetime": .message,
        "com.apple.mobilemail": .message, "com.google.Gmail": .message, "com.microsoft.Office.Outlook": .message,
        "net.whatsapp.WhatsApp": .message, "net.whatsapp.WhatsAppSMB": .message, "org.whispersystems.signal": .message,
        "ph.telegra.Telegraph": .message, "com.facebook.Messenger": .message, "com.hammerandchisel.discord": .message,
        "com.tinyspeck.chatlyio": .message, "com.microsoft.skype.teams": .message, "com.google.hangouts": .message,
        "com.apple.mobilecal": .plan, "com.apple.reminders": .plan, "com.google.calendar": .plan,
        "com.apple.weather": .alarm, "com.apple.Home": .alarm, "io.robbie.HomeAssistant": .alarm,
        "com.ups.UPSiPhone": .delivery, "com.fedex.FedEx-Mobile": .delivery, "com.usps.uspsmobile": .delivery,
        "com.apple.Passbook": .money, "com.venmo.TouchFree": .money, "com.yourcompany.PPClient": .money,
        "com.apple.news": .news, "com.cnn.iphone": .news, "com.nytimes.NYTimes": .news,
        "com.burbn.instagram": .social, "com.facebook.Facebook": .social, "com.atebits.Tweetie2": .social,
        "com.zhiliaoapp.musically": .social, "com.reddit.Reddit": .social, "com.toyopagroup.picaboo": .social,
    ]
}
