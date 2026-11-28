import XCTest
@testable import MusicPlayer

/// The rules that decide whether a song gets renamed. A wrong rename is worse than no rename.
final class SongMatchingTests: XCTestCase {
    typealias S = SongIdentificationService

    func testSameSongFromPlaylistMatches() {
        let score = S.testMatchScore(
            claimTitle: "Devil In A New Dress", claimArtist: "Kanye West", claimSource: "Spotify playlist",
            title: "Devil In A New Dress", artist: "Kanye West, Rick Ross", duration: 351, localDuration: 352)
        XCTAssertNotNil(score)
    }

    func testRemixIsNotTheOriginal() {
        XCTAssertNil(S.testMatchScore(
            claimTitle: "Runaway", claimArtist: "Kanye West", claimSource: "Spotify playlist",
            title: "Runaway (Remix)", artist: "Kanye West", duration: 548, localDuration: 548))
        XCTAssertNil(S.testMatchScore(
            claimTitle: "Runaway (Live)", claimArtist: "Kanye West", claimSource: "Spotify playlist",
            title: "Runaway", artist: "Kanye West", duration: 548, localDuration: 548))
    }

    func testDifferentArtistIsRejected() {
        XCTAssertNil(S.testMatchScore(
            claimTitle: "Hello", claimArtist: "Adele", claimSource: "Video title",
            title: "Hello", artist: "Lionel Richie", duration: 295, localDuration: 295))
    }

    func testMusicVideoWithLongIntroStillMatchesTrustedName() {
        // Video is a minute longer than the album version (skit/intro) — same song.
        XCTAssertNotNil(S.testMatchScore(
            claimTitle: "Bound 2", claimArtist: "Kanye West", claimSource: "YouTube Music info",
            title: "Bound 2", artist: "Kanye West", duration: 229, localDuration: 289))
    }

    func testGuessFromVideoTitleMustMatchLengthTightly() {
        XCTAssertNil(S.testMatchScore(
            claimTitle: "Bound 2", claimArtist: "Kanye West", claimSource: "Video title",
            title: "Bound 2", artist: "Kanye West", duration: 229, localDuration: 289))
        XCTAssertNotNil(S.testMatchScore(
            claimTitle: "Bound 2", claimArtist: "Kanye West", claimSource: "Video title",
            title: "Bound 2", artist: "Kanye West", duration: 229, localDuration: 231))
    }

    func testVideoNoiseIsStripped() {
        XCTAssertEqual(S.stripVersionNoise("Runaway (Official Music Video) ft. Pusha T", keepVersionTags: false), "Runaway")
        XCTAssertEqual(S.stripVersionNoise("Hey Jude - Remastered 2015", keepVersionTags: false), "Hey Jude")
        XCTAssertEqual(S.stripVersionNoise("Power [HD] (Lyrics)", keepVersionTags: false), "Power")
        XCTAssertEqual(S.versionTags(S.stripVersionNoise("Stronger (Live) [Official Video]", keepVersionTags: true)), ["live"])
    }

    func testSimilarityIgnoresCaseAccentsAndArticles() {
        XCTAssertEqual(S.similarity("The Beyoncé Song", "beyonce song"), 1)
        XCTAssertLessThan(S.similarity("Gold Digger", "Golden"), 0.5)
    }

    func testReadsYouTubeMusicBox() {
        let json: [String: Any] = [
            "engagementPanels": [[
                "content": ["items": [[
                    "videoAttributeViewModel": [
                        "title": "Devil In A New Dress",
                        "subtitle": "Kanye West",
                        "secondarySubtitle": ["content": "My Beautiful Dark Twisted Fantasy"],
                        "image": ["sources": [["url": "https://lh3.googleusercontent.com/small"],
                                              ["url": "https://lh3.googleusercontent.com/large"]]]
                    ]
                ]]]
            ]]
        ]
        let song = S.testParseYouTubeMusicSection(json)
        XCTAssertEqual(song?.title, "Devil In A New Dress")
        XCTAssertEqual(song?.artist, "Kanye West")
        XCTAssertEqual(song?.album, "My Beautiful Dark Twisted Fantasy")
        XCTAssertEqual(song?.artworkURL?.absoluteString, "https://lh3.googleusercontent.com/large")
    }

    func testReadsOlderYouTubeInfoRows() {
        func row(_ label: String, _ value: String) -> [String: Any] {
            ["infoRowRenderer": ["title": ["simpleText": label], "defaultMetadata": ["runs": [["text": value]]]]]
        }
        let json: [String: Any] = ["rows": [row("Song", "Power"), row("Artist", "Kanye West"), row("Album", "MBDTF")]]
        let song = S.testParseYouTubeMusicSection(json)
        XCTAssertEqual(song?.title, "Power")
        XCTAssertEqual(song?.artist, "Kanye West")
        XCTAssertEqual(song?.album, "MBDTF")
    }

    func testNoMusicBoxMeansNoGuess() {
        XCTAssertNil(S.testParseYouTubeMusicSection(["contents": ["title": "Some vlog"]]))
    }

    func testArtworkIsUpscaled() {
        let url = URL(string: "https://is1-ssl.mzstatic.com/image/thumb/x/100x100bb.jpg")!
        XCTAssertEqual(S.upscaledArtworkURL(url).absoluteString, "https://is1-ssl.mzstatic.com/image/thumb/x/1000x1000bb.jpg")
    }
}

final class ImportFailureReasonTests: XCTestCase {
    func testErrorsAreExplainedInPlainWords() {
        XCTAssertEqual(PlaylistImportFailureReason.classify("HTTP 403 Forbidden"), .blockedByYouTube)
        XCTAssertEqual(PlaylistImportFailureReason.classify("Sign in to confirm you're not a bot"), .blockedByYouTube)
        XCTAssertEqual(PlaylistImportFailureReason.classify("Video unavailable"), .videoUnavailable)
        XCTAssertEqual(PlaylistImportFailureReason.classify("The request timed out."), .timedOut)
        XCTAssertEqual(PlaylistImportFailureReason.classify("The Internet connection appears to be offline."), .networkError)
        XCTAssertEqual(PlaylistImportFailureReason.classify("Downloaded file is empty"), .emptyDownload)
        XCTAssertEqual(PlaylistImportFailureReason.classify("No playable stream found"), .noPlayableStream)
        XCTAssertEqual(PlaylistImportFailureReason.classify("Something odd"), .other)
    }

    func testEveryReasonHasTitleIconAndAdvice() {
        let all: [PlaylistImportFailureReason] = [
            .notFoundOnYouTube, .videoUnavailable, .noPlayableStream, .blockedByYouTube, .tooLong,
            .networkError, .downloadStalled, .timedOut, .emptyDownload, .conversionFailed, .saveFailed, .other
        ]
        for reason in all {
            XCTAssertFalse(reason.title.isEmpty)
            XCTAssertFalse(reason.systemImage.isEmpty)
            XCTAssertFalse(reason.suggestion.isEmpty)
        }
    }
}

final class DebugLogTests: XCTestCase {
    func testLogLinesEndUpInExportedFile() throws {
        let marker = "test-marker-\(UUID().uuidString)"
        UserDefaults.standard.set(true, forKey: DebugLog.enabledDefaultsKey)
        DebugLog.log(.importer, marker)
        let url = try XCTUnwrap(DebugLog.exportFile())
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.contains("MuseJRM debug log"))
        XCTAssertTrue(text.contains("[IMPORT] \(marker)"))
    }
}
