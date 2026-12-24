import Foundation
import Testing
@testable import Diagnostics

struct LogQueueTests {
    @Test func packsWholeLinesOldestFirstUpToTheLimit() throws {
        var queue = LogQueue()
        let lines = (0..<100).map { "\($0) " + String(repeating: "é", count: 100) }
        for line in lines { _ = queue.add(line, .normal) }
        var sent: [String] = []
        var number = 1
        while let message = queue.message(launch: 3, number: number) {
            #expect(message.text.utf8.count <= 4096)
            var parts = message.text.components(separatedBy: "\n")
            #expect(parts.removeFirst() == "launch=3 message=\(number)")
            sent += parts
            queue.remove(message)
            number += 1
        }
        #expect(sent == lines)
        #expect(number > 2)
    }

    @Test func cutsALineTooLongForAnyMessageBetweenCharacters() throws {
        var queue = LogQueue()
        _ = queue.add(String(repeating: "€", count: 3000), .normal)
        _ = queue.add("next", .normal)
        let first = try #require(queue.message(launch: 1, number: 1))
        #expect(first.text.utf8.count <= 4096)
        #expect(first.text.hasSuffix("€…"))
        queue.remove(first)
        #expect(queue.lines.map(\.text) == ["next"])
    }

    @Test func oldestGoWhenFullAndTheNextMessageSaysHowMany() throws {
        var queue = LogQueue(limit: 1000)
        var rewritten = false
        for n in 0..<100 { if queue.add("line \(n) 0123456789", .normal) == nil { rewritten = true } }
        #expect(rewritten)
        #expect(queue.saved.count <= 1100)
        #expect(queue.lines.last?.text == "line 99 0123456789")
        #expect(queue.missing + queue.lines.count == 100)
        let message = try #require(queue.message(launch: 1, number: 1))
        #expect(message.text.hasPrefix("launch=1 message=1 missing=\(queue.missing)\n"))
        queue.remove(message)
        #expect(queue.missing == 0)
    }

    @Test func linesLostWhileAMessageWasOnItsWayDoNotTakeNewerOnesAlong() throws {
        var queue = LogQueue(limit: 200)
        for n in 0..<5 { _ = queue.add("old \(n)", .normal) }
        let message = try #require(queue.message(launch: 1, number: 1))
        for n in 0..<30 { _ = queue.add("new \(n)", .normal) }
        let kept = queue.lines.count
        queue.remove(message)
        #expect(queue.lines.count == kept)
    }

    @Test func aMessageNeverTakenCountsAsMissing() throws {
        var queue = LogQueue()
        _ = queue.add("a", .normal)
        _ = queue.add("b", .problem)
        let message = try #require(queue.message(launch: 1, number: 1))
        #expect(message.level == .problem)
        queue.remove(message, wasTaken: false)
        #expect(queue.missing == 2)
    }

    @Test func comesBackFromItsFile() {
        var queue = LogQueue(limit: 500)
        var file = Data()
        for n in 0..<60 {
            if let more = queue.add("line \(n)\twith\nbreaks", n == 59 ? .problem : .detail) {
                file += more
            } else {
                file = queue.saved
            }
        }
        let back = LogQueue(saved: file, limit: 500)
        #expect(back.lines.map(\.text) == queue.lines.map(\.text))
        #expect(back.missing == queue.missing)
        #expect(back.hasProblem)
    }
}
