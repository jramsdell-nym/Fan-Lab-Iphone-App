import Foundation
import XCTest

final class FavoriteMetChallengeTests: XCTestCase {
    func testObviousIdleMissingTrackingAndMovingSwing() {
        typealias Frame = FavoriteMetTrackingQuality.Frame
        let initial = (0..<12).map { i -> CGPoint? in CGPoint(x: 0.4 + Double(i % 2) * 0.08, y: 0.25 + Double(i / 2) * 0.09) }
        func frames(count: Int = 60, sweep: Range<Int>, pan: Bool = false, bat: Bool = true) -> [Frame] {
            (0..<count).map { i in
                let offset = pan ? Double(i) * 0.002 : 0
                var joints = initial.map { $0.map { CGPoint(x: $0.x + offset, y: $0.y) } }
                let swing = sweep.contains(i) ? 0.3 : 0
                for wrist in [4, 5] { joints[wrist]?.x += swing }
                return (Double(i) / 30, joints, bat ? CGPoint(x: 0.5 + offset + swing, y: 0.5) : nil)
            }
        }
        XCTAssertNotNil(FavoriteMetTrackingQuality.retakeReason(frames: [], aspectRatio: 1))
        XCTAssertNotNil(FavoriteMetTrackingQuality.retakeReason(frames: frames(sweep: 0..<0, pan: true), aspectRatio: 1.77))
        XCTAssertNotNil(FavoriteMetTrackingQuality.retakeReason(frames: frames(sweep: 30..<31), aspectRatio: 1.77))
        XCTAssertNotNil(FavoriteMetTrackingQuality.retakeReason(frames: frames(sweep: 24..<42, bat: false), aspectRatio: 1.77))
        XCTAssertNil(FavoriteMetTrackingQuality.retakeReason(frames: frames(sweep: 24..<42), aspectRatio: 1.77))
        XCTAssertNil(FavoriteMetTrackingQuality.retakeReason(frames: frames(count: 240, sweep: 184..<201), aspectRatio: 1.77))
        let stationary = frames(sweep: 0..<0)
        XCTAssertNil(FavoriteMetTrackingQuality.reconstructionIssue(frames: stationary, aspectRatio: 1.77))
        let missingWrist: [Frame] = stationary.map { frame in
            var joints = frame.joints
            joints[5] = nil
            return (frame.time, joints, frame.tip)
        }
        XCTAssertNotNil(FavoriteMetTrackingQuality.reconstructionIssue(frames: missingWrist, aspectRatio: 1.77))
        let sparse: [Frame] = (0..<120).map { i in
            (Double(i) / 60, i < 11 ? initial : Array(repeating: nil, count: 12),
             i < 35 ? CGPoint(x: 0.5, y: 0.5) : nil)
        }
        XCTAssertNotNil(FavoriteMetTrackingQuality.reconstructionIssue(frames: sparse, aspectRatio: 1.77))
    }

    private func fixture() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("standings.json")
    }

    private func attempt(_ fan: ChallengeParticipant, score: Double, reference: String = "Lindor-L",
                         version: String = "roster1", swingID: UUID = UUID()) -> ChallengeAttempt {
        ChallengeAttempt(swingID: swingID, participantID: fan.id, referenceID: reference, versionID: version,
                         cosine: score, closestReferenceID: "Soto-L", closestCosine: 0.995)
    }

    @MainActor
    func testSwitchFansRetryTiesAndReopen() async throws {
        let url = fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FavoriteMetStandings(fileURL: url)
        let one = try store.select(name: " Casey ", handedness: .left)
        let two = try store.select(name: "Drew", handedness: .right)
        let three = try store.select(name: "Alex", handedness: .switchHitter)
        let firstSwing = try store.record(attempt(one, score: 0.9134))
        try store.record(firstSwing)
        try store.record(attempt(two, score: 0.9134))
        try store.record(attempt(three, score: 0.9133))
        try store.record(attempt(one, score: 0.80))
        try store.record(attempt(three, score: 0.97, reference: "Lindor-R"))
        try store.record(attempt(three, score: 0.98, version: "roster2"))

        let again = try store.select(name: "casey")
        XCTAssertEqual(again, one)
        let reopened = FavoriteMetStandings(fileURL: url)
        XCTAssertNil(reopened.storageError)
        XCTAssertEqual(reopened.currentParticipant, one)
        XCTAssertEqual(reopened.participants.count, 3)
        XCTAssertEqual(reopened.attempt(for: firstSwing.swingID), firstSwing)
        let ranks = reopened.board(referenceID: "Lindor-L", versionID: "roster1")
        XCTAssertEqual(ranks.map(\.rank), [1, 1, 3])
        XCTAssertEqual(ranks.map(\.best.percent), [91, 91, 91])
        XCTAssertEqual(ranks.first { $0.id == one.id }?.best.swingID, firstSwing.swingID)
        XCTAssertEqual(ranks.last?.best.closestReferenceID, "Soto-L")
        XCTAssertEqual(reopened.board(referenceID: "Lindor-R", versionID: "roster1").first?.best.percent, 97)
        XCTAssertEqual(reopened.board(referenceID: "Lindor-L", versionID: "roster2").first?.best.percent, 98)

        XCTAssertThrowsError(try reopened.record(attempt(two, score: 0.91, swingID: firstSwing.swingID)))
        XCTAssertThrowsError(try reopened.record(attempt(one, score: Double.nan)))
        XCTAssertThrowsError(try reopened.select(name: "  "))
    }

    @MainActor
    func testOldProfileKeepsScoresAndSwitchSidePersistsByPlayer() async throws {
        let url = fixture(), id = UUID()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let legacy: [String: Any] = ["schemaVersion": 1, "participants": [["id": id.uuidString, "name": "Casey"]],
                                     "currentID": id.uuidString, "attempts": []]
        try JSONSerialization.data(withJSONObject: legacy).write(to: url)
        let store = FavoriteMetStandings(fileURL: url)
        let old = try XCTUnwrap(store.currentParticipant)
        XCTAssertNil(old.handedness)
        let recorded = try store.record(attempt(old, score: 0.91))
        XCTAssertThrowsError(try store.select(name: "New player"))
        let edited = try store.select(name: "Casey", handedness: .left)
        XCTAssertEqual(edited.id, id)
        XCTAssertEqual(edited.cameraSide(fallback: "R"), "L")
        let switcher = try store.select(name: "Taylor", handedness: .switchHitter)
        try store.rememberSwitchSide("L")
        XCTAssertEqual(try store.select(name: "Jay", handedness: .right).cameraSide(fallback: "L"), "R")
        let selected = try store.select(name: switcher.name)
        XCTAssertEqual(selected.cameraSide(fallback: "R"), "L")
        let reopened = FavoriteMetStandings(fileURL: url)
        XCTAssertEqual(reopened.currentParticipant, selected)
        XCTAssertEqual(reopened.attempt(for: recorded.swingID), recorded)
    }

    @MainActor
    func testNameOnlyProfilesPersistWithoutOverwritingLegacyHands() async throws {
        let url = fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FavoriteMetStandings(fileURL: url)
        let former = try store.select(name: "Alex", handedness: .switchHitter)
        let guest = try store.select(name: " Guest ", allowNameOnly: true)
        XCTAssertNil(guest.handedness)
        XCTAssertNil(guest.lastSwitchSide)
        XCTAssertEqual(guest.name, "Guest")
        let saved = try store.record(attempt(guest, score: 0.93))

        let reopened = FavoriteMetStandings(fileURL: url)
        XCTAssertEqual(reopened.currentParticipant, guest)
        XCTAssertEqual(try reopened.select(name: "alex", allowNameOnly: true), former)
        XCTAssertEqual(try reopened.select(name: "guest", allowNameOnly: true), guest)
        XCTAssertEqual(reopened.attempt(for: saved.swingID), saved)
        XCTAssertThrowsError(try reopened.select(name: " ", allowNameOnly: true))
    }

    @MainActor
    func testArcadeConfirmationCreatesOneIdentityAndOnePostAcrossRelaunch() async throws {
        let url = fixture(), swingID = UUID()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FavoriteMetStandings(fileURL: url)
        let sharedPhonePlayer = try store.select(name: "Previous player", allowNameOnly: true)
        func result(_ participant: ChallengeParticipant) -> ChallengeAttempt {
            var score = attempt(participant, score: 0.93, swingID: swingID)
            score.globalBoardPlayerID = "soto"
            score.globalBoardOriginID = "test-service"
            return score
        }
        XCTAssertTrue(store.pendingCompetitionAttempts.isEmpty)
        XCTAssertNil(store.attempt(for: swingID))
        let posted = try store.post(swingID: swingID, nickname: " Ace ", makeAttempt: result)
        XCTAssertEqual(store.currentParticipant, sharedPhonePlayer)
        XCTAssertEqual(store.participants.map(\.name), ["Previous player", "Ace"])
        XCTAssertEqual(store.pendingCompetitionAttempts, [posted])
        let reopened = FavoriteMetStandings(fileURL: url)
        XCTAssertEqual(reopened.pendingCompetitionAttempts, [posted])
        XCTAssertEqual(try reopened.post(swingID: swingID, nickname: "ACE", makeAttempt: result), posted)
        XCTAssertThrowsError(try reopened.post(swingID: swingID, nickname: "Other player", makeAttempt: result))
        XCTAssertEqual(reopened.board(referenceID: posted.referenceID, versionID: posted.versionID).map(\.best), [posted])
        XCTAssertEqual(reopened.participants.count, 2)
        try reopened.markCompetitionQueued(swingID: swingID)
        let queued = FavoriteMetStandings(fileURL: url)
        XCTAssertTrue(queued.pendingCompetitionAttempts.isEmpty)
        XCTAssertEqual(queued.attempt(for: swingID), posted)
        XCTAssertEqual(try queued.post(swingID: swingID, nickname: "ace", makeAttempt: result), posted)
        XCTAssertTrue(queued.pendingCompetitionAttempts.isEmpty)
    }

    @MainActor
    func testArcadePostValidatesBeforePersistingAndReusesSavedPlayer() async throws {
        let url = fixture(), swingID = UUID()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FavoriteMetStandings(fileURL: url)
        XCTAssertThrowsError(try store.post(swingID: swingID, nickname: "New") { fan in
            self.attempt(fan, score: .nan, swingID: swingID)
        })
        XCTAssertNil(store.currentParticipant)
        XCTAssertTrue(store.participants.isEmpty)
        XCTAssertNil(store.attempt(for: swingID))
        let fan = try store.select(name: "Soto fan", handedness: .switchHitter)
        _ = try store.select(name: "Current player", handedness: .right)
        let posted = try store.post(swingID: swingID, nickname: "soto FAN") {
            self.attempt($0, score: 0.94, swingID: swingID)
        }
        XCTAssertEqual(posted.participantID, fan.id)
        XCTAssertEqual(store.participants.count, 2)
        XCTAssertEqual(store.participants.first, fan)
        XCTAssertEqual(store.currentParticipant?.name, "Current player")
        XCTAssertTrue(store.pendingCompetitionAttempts.isEmpty, "A local-only board never queues a cloud score.")
    }

    @MainActor
    func testUnreadableBoardIsPreserved() async throws {
        let url = fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let corrupt = Data("unreadable".utf8)
        try corrupt.write(to: url)
        let store = FavoriteMetStandings(fileURL: url)
        XCTAssertNotNil(store.storageError)
        XCTAssertThrowsError(try store.select(name: "Casey"))
        XCTAssertEqual(try Data(contentsOf: url), corrupt)
    }
}
