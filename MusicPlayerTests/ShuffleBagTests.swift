import XCTest
@testable import MusicPlayer

/// "Don't replay songs that just played until the whole shuffle restarts."
final class ShuffleBagTests: XCTestCase {
    private func songs(_ n: Int) -> [String] { (0..<n).map { "Music/song\($0).mp3" } }

    /// Plays `count` songs the way MediaManager does (each pick becomes the current song).
    private func simulatePlays(queue: [String], count: Int, bag: inout ShuffleBag) -> [String] {
        var current: String?
        var played: [String] = []
        for _ in 0..<count {
            guard let next = bag.next(queue: queue, current: current, contextKey: "library", consume: true) else {
                XCTFail("Shuffle returned nothing")
                break
            }
            played.append(next)
            current = next
        }
        return played
    }

    func testEveryCycleIsAPermutationNoRepeatsUntilRestart() {
        for n in [2, 3, 5, 12, 40, 237] {
            for _ in 0..<5 {
                var bag = ShuffleBag()
                let queue = songs(n)
                let played = simulatePlays(queue: queue, count: n * 6, bag: &bag)
                for cycle in 0..<6 {
                    let block = Array(played[(cycle * n)..<((cycle + 1) * n)])
                    XCTAssertEqual(Set(block).count, n, "n=\(n): a song repeated inside shuffle cycle \(cycle + 1)")
                }
            }
        }
    }

    func testNoImmediateRepeatAndRecentSongsStayAwayAcrossReshuffle() {
        for n in [2, 3, 4, 9, 30, 100, 500] {
            let guardCount = max(1, min(10, n / 3))
            for _ in 0..<10 {
                var bag = ShuffleBag()
                let played = simulatePlays(queue: songs(n), count: n * 5, bag: &bag)
                var lastSeen: [String: Int] = [:]
                for (i, song) in played.enumerated() {
                    if let prev = lastSeen[song] {
                        XCTAssertGreaterThan(i - prev, guardCount,
                            "n=\(n): \(song) came back after only \(i - prev) songs")
                    }
                    lastSeen[song] = i
                }
            }
        }
    }

    func testPeekMatchesWhatActuallyPlaysNext() {
        var bag = ShuffleBag()
        let queue = songs(25)
        var current: String?
        for _ in 0..<60 {
            let peeked = bag.next(queue: queue, current: current, contextKey: "p", consume: false)
            let played = bag.next(queue: queue, current: current, contextKey: "p", consume: true)
            XCTAssertEqual(peeked, played)
            current = played
        }
    }

    func testPreviousGoesBackAndNextReturnsToSameSong() {
        var bag = ShuffleBag()
        let queue = songs(20)
        let a = bag.next(queue: queue, current: nil, contextKey: "k", consume: true)!
        let b = bag.next(queue: queue, current: a, contextKey: "k", consume: true)!
        let c = bag.next(queue: queue, current: b, contextKey: "k", consume: true)!
        // Now playing c; going back should return b.
        _ = bag.next(queue: queue, current: c, contextKey: "k", consume: false)
        let back = bag.previous(queue: queue, current: c, contextKey: "k")
        XCTAssertEqual(back, b)
        // Skipping forward from b should play c again (not a random new song).
        let forward = bag.next(queue: queue, current: b, contextKey: "k", consume: true)
        XCTAssertEqual(forward, c)
    }

    func testNewSongsAddedMidCycleStillPlayOnceAndDeletedSongsNeverPlay() {
        var bag = ShuffleBag()
        var queue = songs(10)
        var current: String?
        var played: [String] = []
        for step in 0..<10 {
            if step == 3 { queue.append("Music/new.mp3") }
            if step == 4 { queue.removeAll { $0 == "Music/song9.mp3" && $0 != current } }
            guard let next = bag.next(queue: queue, current: current, contextKey: "k", consume: true) else { break }
            played.append(next)
            current = next
        }
        XCTAssertEqual(Set(played).count, played.count, "repeat inside one cycle")
        XCTAssertTrue(played.contains("Music/new.mp3"))
        let afterDelete = played.dropFirst(4)
        XCTAssertFalse(afterDelete.contains("Music/song9.mp3"))
    }

    func testChangingPlaylistRestartsShuffle() {
        var bag = ShuffleBag()
        let first = songs(5)
        _ = simulatePlays(queue: first, count: 3, bag: &bag)
        let other = (0..<8).map { "Other/track\($0).mp3" }
        var current: String?
        var played: [String] = []
        for _ in 0..<8 {
            let next = bag.next(queue: other, current: current, contextKey: "playlist-2", consume: true)!
            played.append(next)
            current = next
        }
        XCTAssertEqual(Set(played), Set(other))
    }
}
