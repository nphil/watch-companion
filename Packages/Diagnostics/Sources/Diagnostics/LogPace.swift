import Foundation

/// When to send. On screen: ten seconds after the first waiting line, a problem at once. In the background the app is
/// awake only for moments that are there anyway: it sends when a wake-up's lines have been written, at most every five
/// minutes, and a problem at once. A server out of reach is tried again only after a few minutes. Times are seconds since
/// 1970, so that the last send and the last failure count across launches.
public struct LogPace: Sendable {
    public static let onScreen = 10.0, problemDelay = 0.5, background = 300.0, afterFailure = 180.0
    /// A wake-up's lines are written when none came for `quiet`, or after `longest` at the latest. A longer gap than
    /// `gap` starts the next wake-up.
    private static let quiet = 2.0, longest = 8.0, gap = 10.0

    public private(set) var sent: Double?
    private var waiting: Double?
    private var problem: Double?
    private var burst = 0.0, last = -Double.infinity
    public private(set) var blockedUntil: Double
    /// The server's own limit is 60 messages at once and one every five seconds; this stays well inside.
    private var tokens = 30.0, filled: Double?

    public init(sent: Double? = nil, blockedUntil: Double = 0) {
        (self.sent, self.blockedUntil) = (sent, blockedUntil)
    }

    public mutating func arrived(_ level: LogLevel, at now: Double) {
        if now - last > Self.gap { burst = now }
        last = now
        waiting = waiting ?? now
        if level == .problem { problem = problem ?? now }
    }

    /// When the next message is to go. Nil: with the next line.
    public func due(inFront: Bool, now: Double) -> Double? {
        guard let waiting else { return nil }
        var time: Double
        if let problem {
            time = problem + Self.problemDelay
        } else if inFront {
            time = waiting + Self.onScreen
        } else {
            if let sent, now < sent + Self.background { return nil }
            time = min(last + Self.quiet, burst + Self.longest)
        }
        let allowed = max(blockedUntil, tokenTime(now))
        if !inFront, allowed > now { return nil }
        return max(time, allowed)
    }

    /// Whether another message may go right now, and takes it off the allowance.
    public mutating func take(now: Double) -> Bool {
        fill(now)
        guard now >= blockedUntil, tokens >= 1 else { return false }
        tokens -= 1
        return true
    }

    private mutating func fill(_ now: Double) {
        tokens = min(30, tokens + max(0, now - (filled ?? now)) / 10)
        filled = now
    }

    private func tokenTime(_ now: Double) -> Double {
        let have = min(30, tokens + max(0, now - (filled ?? now)) / 10)
        return have >= 1 ? now : now + (1 - have) * 10
    }

    public mutating func succeeded(at now: Double, isEmpty: Bool, hasProblem: Bool) {
        sent = now
        blockedUntil = 0
        // What is left came meanwhile: it waits its turn like any new line.
        waiting = isEmpty ? nil : now
        if !hasProblem { problem = nil }
    }

    /// Nothing went: three minutes, or longer, up to an hour, when the server says so.
    public mutating func failed(at now: Double, retryAfter: Double? = nil) {
        blockedUntil = now + min(max(retryAfter ?? 0, Self.afterFailure), 3600)
    }

    /// Something changed: what failed before may work now.
    public mutating func unblock() {
        blockedUntil = 0
    }
}
