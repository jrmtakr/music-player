import XCTest
@testable import MusicPlayer

/// Lyrics that don't line up on music videos: the video has an intro and a skit in the middle,
/// so LRCLIB's album timings are off. Listening should re-time each line to where it's heard.
final class LyricsAlignmentTests: XCTestCase {
    private let lineCount = 24
    private let introSeconds = 12.0      // video starts 12 s before the album version
    private let skitAfterLine = 11       // a 20 s skit is inserted after this line
    private let skitSeconds = 20.0

    private func lyricWords(_ line: Int) -> [String] {
        (0..<6).map { "word\(line)x\($0)" }
    }

    private func albumTime(_ line: Int) -> Double { 8 + Double(line) * 7 }

    private func videoTime(_ line: Int) -> Double {
        albumTime(line) + introSeconds + (line > skitAfterLine ? skitSeconds : 0)
    }

    private func makeLyrics() -> ResolvedTrackLyrics {
        let lines = (0..<lineCount).map { i in
            SyncedLyricLine(startTime: albumTime(i), endTime: albumTime(i) + 6, text: lyricWords(i).joined(separator: " "))
        }
        return ResolvedTrackLyrics(
            cacheKey: "test", trackTitle: "Test Song", artistName: "Test Artist",
            isTimeSynced: true, sourceLabel: "LRCLIB", attributionText: "LRCLIB",
            syncedOffsetSeconds: 0, lines: lines)
    }

    /// What speech recognition "heard" in the video. `skipLines` were sung but not recognized.
    private func makeHeard(skipLines: Set<Int> = [], mishearEvery: Int = 0) -> [HeardWord] {
        var heard: [HeardWord] = []
        // Intro chatter that isn't in the lyrics.
        heard += ["yo", "welcome", "back", "check", "this"].enumerated().map { HeardWord(token: $1, time: 1 + Double($0)) }
        for i in 0..<lineCount {
            if i == skitAfterLine + 1 {
                let skitStart = videoTime(skitAfterLine) + 7
                heard += ["man", "where", "were", "you", "last", "night", "talking", "about"].enumerated()
                    .map { HeardWord(token: $1, time: skitStart + Double($0) * 2) }
            }
            guard !skipLines.contains(i) else { continue }
            for (k, word) in lyricWords(i).enumerated() {
                var token = word
                if mishearEvery > 0, (i * 6 + k) % mishearEvery == 0 { token = "misheard\(i)\(k)" }
                heard.append(HeardWord(token: token, time: videoTime(i) + 0.15 + Double(k) * 0.8))
            }
        }
        return heard
    }

    func testLinesMoveToWhereTheyAreHeardInTheVideo() throws {
        let aligned = try XCTUnwrap(SongAudioListener.align(lyrics: makeLyrics(), heard: makeHeard()))
        for (i, line) in aligned.lines.enumerated() {
            XCTAssertEqual(line.startTime, videoTime(i), accuracy: 0.5, "line \(i) off by \(line.startTime - videoTime(i))s")
        }
        XCTAssertEqual(aligned.syncedOffsetSeconds, 0)
    }

    func testLinesThatWereNotHeardAreStillPlacedCorrectly() throws {
        let aligned = try XCTUnwrap(SongAudioListener.align(lyrics: makeLyrics(), heard: makeHeard(skipLines: [3, 4, 15, 20])))
        for i in [3, 4, 15, 20] {
            XCTAssertEqual(aligned.lines[i].startTime, videoTime(i), accuracy: 1.0, "unheard line \(i)")
        }
    }

    func testSomeMisheardWordsDontBreakTiming() throws {
        let aligned = try XCTUnwrap(SongAudioListener.align(lyrics: makeLyrics(), heard: makeHeard(mishearEvery: 5)))
        var bad = 0
        for (i, line) in aligned.lines.enumerated() where abs(line.startTime - videoTime(i)) > 1.0 { bad += 1 }
        XCTAssertLessThanOrEqual(bad, 1, "\(bad) lines off by more than 1s")
    }

    func testLinesStayInOrder() throws {
        let aligned = try XCTUnwrap(SongAudioListener.align(lyrics: makeLyrics(), heard: makeHeard(mishearEvery: 3)))
        for i in 1..<aligned.lines.count {
            XCTAssertGreaterThanOrEqual(aligned.lines[i].startTime, aligned.lines[i - 1].startTime)
        }
    }

    func testNothingHeardMeansNoChange() {
        XCTAssertNil(SongAudioListener.align(lyrics: makeLyrics(), heard: []))
    }

    // MARK: - When listening is skipped (speed)

    func testAlbumLengthFileWithConfirmedNameSkipsListening() {
        XCTAssertFalse(SongAudioListener.needsListening(identifiedDuration: 229, fileDuration: 230.5, nameConfirmed: true))
    }

    func testMusicVideoStillGetsListenedTo() {
        XCTAssertTrue(SongAudioListener.needsListening(identifiedDuration: 229, fileDuration: 289, nameConfirmed: true))
    }

    func testUnconfirmedNameStillGetsListenedTo() {
        XCTAssertTrue(SongAudioListener.needsListening(identifiedDuration: 229, fileDuration: 229, nameConfirmed: false))
        XCTAssertTrue(SongAudioListener.needsListening(identifiedDuration: nil, fileDuration: 229, nameConfirmed: true))
    }

    func testVoiceRecognitionDefaultsOn() {
        UserDefaults.standard.removeObject(forKey: SongAudioListener.voiceRecognitionDefaultsKey)
        XCTAssertTrue(SongAudioListener.isVoiceRecognitionEnabled)
        UserDefaults.standard.set(false, forKey: SongAudioListener.voiceRecognitionDefaultsKey)
        XCTAssertFalse(SongAudioListener.isVoiceRecognitionEnabled)
        UserDefaults.standard.removeObject(forKey: SongAudioListener.voiceRecognitionDefaultsKey)
    }

    // MARK: - "Is this really the song?" verdict

    func testHearingTheLyricsConfirmsTheSong() {
        let verdict = SongAudioListener.verdict(heard: makeHeard(), lyrics: makeLyrics())
        guard case .confirmed = verdict else { return XCTFail("expected confirmed, got \(verdict)") }
    }

    func testHearingADifferentSongContradicts() {
        let other = (0..<120).map { HeardWord(token: "different\($0)", time: Double($0)) }
        let verdict = SongAudioListener.verdict(heard: other, lyrics: makeLyrics())
        guard case .contradicted = verdict else { return XCTFail("expected contradicted, got \(verdict)") }
    }

    func testInstrumentalOrBarelyHeardIsInconclusive() {
        let few = (0..<10).map { HeardWord(token: "word0x\($0 % 6)", time: Double($0)) }
        XCTAssertEqual(SongAudioListener.verdict(heard: few, lyrics: makeLyrics()), .inconclusive)
    }
}
