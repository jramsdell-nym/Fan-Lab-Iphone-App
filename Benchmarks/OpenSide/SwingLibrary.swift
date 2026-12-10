import AVFoundation
import Foundation
import QuartzCore

/// Each completed take is an immutable directory. Listing the library reads only its small receipts.
enum SwingLibrary {
    enum Source: String, Codable, Sendable { case camera, filmRoom }

    struct Challenge: Codable, Hashable, Sendable {
        let referenceID: String
        let versionID: String
    }

    struct Entry: Identifiable, Codable, Hashable, Sendable {
        let id: UUID
        let capturedAt: Date
        let title: String
        let battingSide: String
        let source: Source
        let frameCount: Int
        let duration: Double
        let hasVideo: Bool
        let packageRelease: String
        let sampleID: String?
        let sampleSHA256: String?
        var capturedNickname: String?
        var challenge: Challenge?
        fileprivate let sourceFile: String
        fileprivate let schemaVersion: Int
    }

    struct PendingBattingSideCapture: Identifiable, Hashable, Sendable {
        let id: UUID
        let capturedAt: Date
        let movieURL: URL
        let duration: Double
        let frameCount: Int?
        let capturedNickname: String?
        let participantID: UUID?
        let targetReferenceID: String?
        let droppedFrames: Int?
        let exposureMetrics: [String: Double]
        let trackingIssue: String?
    }

    // Both new side-confirmation receipts and Build 2 receipts use the original capture UUID.
    private struct CaptureStatus: Codable {
        let schemaVersion: Int
        let captureID: UUID
        var capturedAt: String?           // Build 2 ISO-8601 capture receipt
        var recordedAt: Date?             // Full-precision date on new pending captures
        var battingSide: String?
        var reason: String?
        var stage: String?
        var frameCount: Int?
        var duration: Double?
        var capturedNickname: String?
        var participantID: UUID?
        var targetReferenceID: String?
        var droppedFrames: Int?
        var exposureMetrics: [String: Double]?
        var trackingIssue: String?

        static func read(_ file: URL, for id: UUID) -> Self? {
            guard let bytes = try? Data(contentsOf: file), let receipt = try? JSONDecoder().decode(Self.self, from: bytes),
                  receipt.schemaVersion == 1, receipt.captureID == id else { return nil }
            return receipt
        }

        var isLegacySideFailure: Bool {
            let message = "Couldn’t tell which side you batted from"
            guard stage == "reconstruction", let reason else { return false }
            return reason == message || reason == message + "." || reason.hasPrefix(message + ". ")
        }
    }

    private static let pendingStatusLock = NSLock()

    private struct Tracking: Codable {
        let aspectRatio: CGFloat
        let frames: [SwingVideoFrame]

        func validate(frameCount: Int) throws {
            guard aspectRatio.isFinite, aspectRatio > 0, frameCount >= 2, frames.count == frameCount,
                  frames.allSatisfy({ $0.presentationSeconds.isFinite && $0.joints.count == 12 }),
                  zip(frames, frames.dropFirst()).allSatisfy({ $0.presentationSeconds < $1.presentationSeconds }) else {
                throw BenchmarkFailure("This swing has incomplete video tracking.")
            }
        }
    }

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SwingLibrary", isDirectory: true)
    }

    private static func prepareDirectory(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Only the app's private swing library is device-local. Test and caller-provided locations
        // keep their own backup settings.
        guard directory.standardizedFileURL == SwingLibrary.directory.standardizedFileURL else { return }
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    static func list(directory: URL = SwingLibrary.directory) throws -> [Entry] {
        let files = FileManager.default
        guard files.fileExists(atPath: directory.path) else { return [] }
        let folders = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                     options: .skipsHiddenFiles)
        return folders.compactMap { folder in
            guard let id = UUID(uuidString: folder.lastPathComponent) else { return nil }
            return try? readEntry(in: folder, expectedID: id)
        }.sorted {
            if $0.capturedAt == $1.capturedAt { return $0.id.uuidString > $1.id.uuidString }
            return $0.capturedAt > $1.capturedAt
        }
    }

    static func save(id: UUID, capturedAt: Date, swing: BenchmarkCompletion, sample: FilmRoomSample?,
                     packageRelease: String, targetReferenceID: String? = nil, matchLibrary: MetsMatchLibrary? = nil,
                     directory: URL = SwingLibrary.directory) throws -> Entry {
        let destination = directory.appendingPathComponent(id.uuidString, isDirectory: true)
        let recovering = swing.mode == "saved-camera-side-confirmation"
        if recovering {
            guard sample == nil, let original = cameraMovieURL(id: id, directory: directory),
                  swing.videoReplay?.url.standardizedFileURL == original.standardizedFileURL else {
                throw BenchmarkFailure("This confirmation does not match the saved swing video.")
            }
        }
        if FileManager.default.fileExists(atPath: destination.path) { return try readEntry(in: destination, expectedID: id) }
        guard let replay = swing.videoReplay, ["L", "R"].contains(swing.battingSide), !packageRelease.isEmpty else {
            throw BenchmarkFailure("This swing is missing the information needed for the library.")
        }
        let source: Source = sample == nil ? .camera : .filmRoom
        switch source {
        case .camera:
            guard swing.mode == "live-camera-end-of-input" || recovering else {
                throw BenchmarkFailure("This recording is not a camera capture.")
            }
        case .filmRoom:
            guard let sample, swing.mode == "saved-video-postcapture-proxy",
                  replay.url.standardizedFileURL == sample.url.standardizedFileURL else {
                throw BenchmarkFailure("This recording does not match the selected Film Room clip.")
            }
        }
        let tracking = Tracking(aspectRatio: replay.aspectRatio, frames: replay.frames)
        try tracking.validate(frameCount: swing.frameCount)
        var entry = Entry(id: id, capturedAt: capturedAt, title: sample?.title ?? "Camera swing",
                          battingSide: swing.battingSide, source: source, frameCount: swing.frameCount,
                          duration: replay.duration, hasVideo: true, packageRelease: packageRelease, sampleID: sample?.id,
                          sampleSHA256: sample?.sha256, capturedNickname: source == .camera ? swing.capturedNickname : nil,
                          sourceFile: swing.source, schemaVersion: 1)
        if let targetReferenceID, let matchLibrary {
            entry.challenge = Challenge(referenceID: targetReferenceID, versionID: matchLibrary.boardVersion(practice: sample != nil))
        }
        if source == .camera { _ = try preserveCameraMovie(id: id, from: replay.url, directory: directory) }
        return try publish(entry, directory: directory) { staged in
            let encoder = JSONEncoder()
            try encoder.encode(swing.motion).write(to: staged.appendingPathComponent("motion.json"))
            try encoder.encode(tracking).write(to: staged.appendingPathComponent("tracking.json"))
            if source == .camera {
                let modelReceipt = Bundle.main.url(forResource: "benchmark-config", withExtension: "json")
                    .flatMap { try? Data(contentsOf: $0) }
                    .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
                var summary: [String: Any] = [
                    "schemaVersion": 1, "captureID": id.uuidString.lowercased(),
                    "capturedAt": ISO8601DateFormatter().string(from: capturedAt),
                    "battingSide": entry.battingSide, "sourceFrames": entry.frameCount,
                    "outputFrames": swing.motion.time_seconds.count, "durationSeconds": entry.duration,
                    "solveStatus": "solved", "packageRelease": packageRelease,
                    "modelProvenance": modelReceipt.filter { ["bodyModel","bodyPrecision","endpointModel","batHead",
                        "packageManifestSHA256","packageReleaseMetadata","matchLibraryManifestSHA256"].contains($0.key) },
                    "pipelineMetrics": swing.metrics.filter { $0.value.isFinite },
                    "appBuild": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
                ]
                #if SWING_DESIGN
                summary["battingSideSource"] = recovering ? "operator-confirmed" : "automatically-detected"
                #endif
                if let targetReferenceID { summary["targetReferenceID"] = targetReferenceID }
                if let reason = FavoriteMetTrackingQuality.retakeReason(for: swing.videoReplay) {
                    summary["challengeEligible"] = false; summary["retakeReason"] = reason
                } else { summary["challengeEligible"] = true }
                if let matchLibrary, let result = try? matchLibrary.match(embedding: swing.motion.embedding) {
                    addMatch(result, catalog: matchLibrary, to: &summary)
                } else { summary["matchStatus"] = "unavailable" }
                try JSONSerialization.data(withJSONObject: summary, options: .sortedKeys)
                    .write(to: staged.appendingPathComponent("analysis.json"))
            }
        }
    }

    private static func publish(_ entry: Entry, directory: URL, write: (URL) throws -> Void) throws -> Entry {
        let files = FileManager.default
        let destination = directory.appendingPathComponent(entry.id.uuidString, isDirectory: true)
        try prepareDirectory(directory)
        // Stage on the same volume. A crash leaves temporary data and never publishes half a take.
        let temporary = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                      appropriateFor: destination, create: true)
        defer { try? files.removeItem(at: temporary) }
        let staged = temporary.appendingPathComponent(entry.id.uuidString, isDirectory: true)
        try files.createDirectory(at: staged, withIntermediateDirectories: false)
        try write(staged)
        try JSONEncoder().encode(entry).write(to: staged.appendingPathComponent("entry.json"))
        do {
            try files.moveItem(at: staged, to: destination)
        } catch {
            // Two attempts with the same stable ID can finish together.
            if files.fileExists(atPath: destination.path) { return try readEntry(in: destination, expectedID: entry.id) }
            throw error
        }
        return entry
    }

    static func preserveCameraMovie(id: UUID, from temporaryURL: URL, directory: URL = SwingLibrary.directory) throws -> URL {
        let files = FileManager.default
        try prepareDirectory(directory)
        let originals = directory.appendingPathComponent("Originals", isDirectory: true)
        try files.createDirectory(at: originals, withIntermediateDirectories: true)
        let destination = originals.appendingPathComponent(id.uuidString).appendingPathExtension("mov")
        if files.fileExists(atPath: destination.path) { return destination }
        // tmp and Application Support normally share a volume. A hard link retains the finalized movie
        // in one atomic operation and keeps the original URL usable by the live replay.
        do {
            try files.linkItem(at: temporaryURL, to: destination)
        } catch {
            if files.fileExists(atPath: destination.path) { return destination }
            let temporary = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                          appropriateFor: destination, create: true)
            defer { try? files.removeItem(at: temporary) }
            let copy = temporary.appendingPathComponent(destination.lastPathComponent)
            try files.copyItem(at: temporaryURL, to: copy)
            do { try files.moveItem(at: copy, to: destination) }
            catch {
                guard files.fileExists(atPath: destination.path) else { throw error }
            }
        }
        return destination
    }

    static func cameraMovieURL(id: UUID, directory: URL = SwingLibrary.directory) -> URL? {
        let url = directory.appendingPathComponent("Originals", isDirectory: true)
            .appendingPathComponent(id.uuidString).appendingPathExtension("mov")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func cameraMovieURL(for entry: Entry, directory: URL = SwingLibrary.directory) -> URL? {
        guard entry.source == .camera, entry.hasVideo else { return nil }
        return cameraMovieURL(id: entry.id, directory: directory)
    }

    static func savePendingBattingSide(id: UUID, capturedAt: Date, frameCount: Int, capture: CapturedBenchmark,
                                       capturedNickname: String?, participantID: UUID?, targetReferenceID: String?,
                                       trackingIssue: String? = nil, directory: URL = SwingLibrary.directory) throws -> PendingBattingSideCapture {
        guard let original = cameraMovieURL(id: id, directory: directory),
              original.standardizedFileURL == capture.url.standardizedFileURL, frameCount >= 2,
              capture.duration.isFinite, capture.duration > 0, capture.droppedFrames >= 0 else {
            throw BenchmarkFailure("The original swing video isn't available for side confirmation.")
        }
        let folder = directory.appendingPathComponent("CaptureStatus").appendingPathComponent(id.uuidString)
        let marker = folder.appendingPathComponent("pending-side.json")
        // Retries must keep the original participant, timestamp and challenge.
        try pendingStatusLock.withLock {
            guard !FileManager.default.fileExists(atPath: marker.path) else { return }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let receipt = CaptureStatus(schemaVersion: 1, captureID: id,
                recordedAt: capturedAt, frameCount: frameCount, duration: capture.duration, capturedNickname: capturedNickname,
                participantID: participantID, targetReferenceID: targetReferenceID,
                droppedFrames: capture.droppedFrames, exposureMetrics: capture.exposureMetrics, trackingIssue: trackingIssue)
            try JSONEncoder().encode(receipt).write(to: marker, options: .atomic)
        }
        guard let pending = pendingBattingSideCapture(id: id, directory: directory) else {
            throw BenchmarkFailure("The saved swing could not be opened for side confirmation.")
        }
        return pending
    }

    static func markInsufficientTracking(_ capture: PendingBattingSideCapture, reason: String,
                                         directory: URL = SwingLibrary.directory) throws -> PendingBattingSideCapture {
        guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let existing = pendingBattingSideCapture(id: capture.id, directory: directory) else {
            throw BenchmarkFailure("This saved swing is unavailable.")
        }
        guard existing.trackingIssue == nil else { return existing }
        let file = directory.appendingPathComponent("CaptureStatus").appendingPathComponent(capture.id.uuidString)
            .appendingPathComponent("tracking-issue.json")
        try pendingStatusLock.withLock {
            guard !FileManager.default.fileExists(atPath: file.path) else { return }
            let issue = CaptureStatus(schemaVersion: 1, captureID: capture.id, trackingIssue: reason)
            try JSONEncoder().encode(issue).write(to: file, options: .atomic)
        }
        guard let updated = pendingBattingSideCapture(id: capture.id, directory: directory), updated.trackingIssue != nil else {
            throw BenchmarkFailure("Couldn’t save the tracking status for this swing.")
        }
        return updated
    }

    static func pendingBattingSideCaptures(directory: URL = SwingLibrary.directory) throws -> [PendingBattingSideCapture] {
        let statuses = directory.appendingPathComponent("CaptureStatus")
        guard FileManager.default.fileExists(atPath: statuses.path) else { return [] }
        let folders = try FileManager.default.contentsOfDirectory(at: statuses, includingPropertiesForKeys: nil,
                                                                   options: .skipsHiddenFiles)
        return Set(folders.compactMap { UUID(uuidString: $0.lastPathComponent) })
            .compactMap { pendingBattingSideCapture(id: $0, directory: directory) }
            .sorted {
                if $0.capturedAt == $1.capturedAt { return $0.id.uuidString > $1.id.uuidString }
                return $0.capturedAt > $1.capturedAt
            }
    }

    static func pendingBattingSideCapture(id: UUID, directory: URL = SwingLibrary.directory) -> PendingBattingSideCapture? {
        let files = FileManager.default
        let folder = directory.appendingPathComponent("CaptureStatus").appendingPathComponent(id.uuidString)
        guard !files.fileExists(atPath: directory.appendingPathComponent(id.uuidString).path),
              let movie = cameraMovieURL(id: id, directory: directory) else { return nil }
        let marker = folder.appendingPathComponent("pending-side.json")
        let receipt: CaptureStatus?
        if files.fileExists(atPath: marker.path) {
            guard let pending = CaptureStatus.read(marker, for: id),
                  let count = pending.frameCount, count >= 2,
                  let recordedDuration = pending.duration, recordedDuration.isFinite, recordedDuration > 0,
                  let dropped = pending.droppedFrames, dropped >= 0 else { return nil }
            receipt = pending
        } else {
            guard CaptureStatus.read(folder.appendingPathComponent("failure.json"), for: id)?.isLegacySideFailure == true
            else { return nil }
            let captured = folder.appendingPathComponent("capture.json")
            receipt = CaptureStatus.read(captured, for: id)
            if files.fileExists(atPath: captured.path), receipt == nil { return nil }
            if let side = receipt?.battingSide, ["L", "R"].contains(side) { return nil }
        }
        guard let values = try? movie.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .creationDateKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let fileSize = values.fileSize, fileSize > 0 else { return nil }
        let date: Date
        if let recordedAt = receipt?.recordedAt {
            date = recordedAt
        } else if let timestamp = receipt?.capturedAt {
            guard let capturedAt = ISO8601DateFormatter().date(from: timestamp) else { return nil }
            date = capturedAt
        } else {
            guard let created = values.creationDate else { return nil }
            date = created
        }
        guard hasCompleteMovieBoxes(at: movie, size: UInt64(fileSize)) else { return nil }
        let asset = AVURLAsset(url: movie)
        let movieDuration = asset.duration.seconds
        guard asset.isPlayable, asset.tracks(withMediaType: .video).first != nil,
              movieDuration.isFinite, movieDuration > 0 else { return nil }
        return PendingBattingSideCapture(id: id, capturedAt: date, movieURL: movie,
            duration: receipt?.duration ?? movieDuration, frameCount: receipt?.frameCount,
            capturedNickname: receipt?.capturedNickname, participantID: receipt?.participantID,
            targetReferenceID: receipt?.targetReferenceID, droppedFrames: receipt?.droppedFrames,
            exposureMetrics: receipt?.exposureMetrics ?? [:], trackingIssue: receipt?.trackingIssue ??
                CaptureStatus.read(folder.appendingPathComponent("tracking-issue.json"), for: id)?.trackingIssue)
    }

    // QuickTime and MP4 may put the index before the video data. AVFoundation will still
    // report a playable track if the movie was cut short, so check container bounds too.
    private static func hasCompleteMovieBoxes(at url: URL, size: UInt64) -> Bool {
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            var offset: UInt64 = 0
            while offset < size {
                try file.seek(toOffset: offset)
                guard let header = try file.read(upToCount: 8), header.count == 8 else { return false }
                var length = UInt64(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).bigEndian })
                var headerSize: UInt64 = 8
                if length == 0 { return true } // The last box extends to EOF.
                if length == 1 {
                    guard let extended = try file.read(upToCount: 8), extended.count == 8 else { return false }
                    length = extended.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).bigEndian }
                    headerSize = 16
                }
                guard length >= headerSize, length <= size - offset else { return false }
                offset += length
            }
            return offset == size
        } catch { return false }
    }

    static func syncArtifacts(for id: UUID, directory: URL = SwingLibrary.directory) -> [(String, URL)] {
        let solved = directory.appendingPathComponent(id.uuidString)
        let status = directory.appendingPathComponent("CaptureStatus").appendingPathComponent(id.uuidString)
        var artifacts: [(String, URL)] = []
        if let movie = cameraMovieURL(id: id, directory: directory) { artifacts.append(("original.mov", movie)) }
        else if (try? readEntry(in: solved, expectedID: id))?.source != .camera { return [] }
        for (folder, names) in [(status, ["capture.json", "failure.json"]),
                                (solved, ["tracking.json", "motion.json", "entry.json", "analysis.json"])] {
            for name in names {
                let file = folder.appendingPathComponent(name)
                if name == "failure.json", FileManager.default.fileExists(atPath: solved.appendingPathComponent("entry.json").path),
                   CaptureStatus.read(file, for: id)?.isLegacySideFailure == true { continue }
                if FileManager.default.fileExists(atPath: file.path) { artifacts.append((name, file)) }
            }
        }
        return artifacts
    }

    /// Some older camera entries have the 3D reconstruction but no preserved camera movie or tracking.
    /// Keep what exists and distinguish a match recalculated today from original model/score evidence.
    static func recoverCameraAnalytics(directory: URL = SwingLibrary.directory) -> [UUID] {
        let camera = ((try? list(directory: directory)) ?? []).filter { $0.source == .camera }
        let matchingRelease = try? BenchmarkConfiguration.load().packageRelease
        var catalog: MetsMatchLibrary?
        for entry in camera {
            let folder = directory.appendingPathComponent(entry.id.uuidString)
            let file = folder.appendingPathComponent("analysis.json")
            guard !FileManager.default.fileExists(atPath: file.path) else { continue }
            struct HistoricalEmbedding: Decodable { let embedding: [Float] }
            var summary: [String: Any] = [
                "schemaVersion": 1, "captureID": entry.id.uuidString.lowercased(), "solveStatus":"solved",
                "capturedAt": ISO8601DateFormatter().string(from: entry.capturedAt), "battingSide": entry.battingSide,
                "sourceFrames": entry.frameCount, "packageRelease": entry.packageRelease,
                "analyticsOrigin": "recovered-from-local-library", "matchStatus": "unavailable",
                "originalAvailable": cameraMovieURL(for: entry, directory: directory) != nil
            ]
            if entry.packageRelease == matchingRelease,
               let data = try? Data(contentsOf: folder.appendingPathComponent("motion.json"), options: .mappedIfSafe),
               let stored = try? JSONDecoder().decode(HistoricalEmbedding.self, from: data) {
                if catalog == nil { catalog = try? MetsMatchLibrary.load() }
                if let catalog, let result = try? catalog.match(embedding: stored.embedding) {
                    addMatch(result, catalog: catalog, to: &summary)
                    summary["matchOrigin"] = "recalculated"
                }
            }
            if let data = try? JSONSerialization.data(withJSONObject: summary, options: .sortedKeys) {
                try? data.write(to: file, options: .atomic)
            }
        }
        return camera.map(\.id)
    }

    private static func addMatch(_ result: MetsMatchResult, catalog: MetsMatchLibrary, to summary: inout [String: Any]) {
        summary["matchStatus"] = "scored"
        summary["catalogVersion"] = catalog.versionID
        summary["winnerReferenceID"] = result.winner.id
        summary["winnerCosine"] = result.cosine
        summary["references"] = catalog.players.compactMap { player -> [String: Any]? in
            guard let score = result.cosine(for: player.id) else { return nil }
            return ["id": player.id, "playerID": player.playerID, "side": player.side, "cosine": score]
        }
    }

    // Serialize capture and detector callbacks so the first resolved side wins.
    @MainActor
    static func saveCaptureStatus(id: UUID, name: String, fields: [String: Any]) throws {
        let dir = directory.appendingPathComponent("CaptureStatus").appendingPathComponent(id.uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(name)
        let side = (fields["battingSide"] as? String).flatMap { ["L", "R"].contains($0) ? $0 : nil }
        var receipt: [String: Any]
        if FileManager.default.fileExists(atPath: file.path) {
            guard name == "capture.json", let side else { return }
            let existing = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
            guard let saved = existing as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
            guard saved["battingSide"] == nil || saved["battingSide"] is NSNull else { return }
            // The timestamp, app build and every other field describe the original capture.
            receipt = saved
            receipt["battingSide"] = side
        } else {
            receipt = fields
            if name == "capture.json" { receipt["battingSide"] = side }
            receipt["schemaVersion"] = 1
            receipt["captureID"] = id.uuidString.lowercased()
            #if targetEnvironment(simulator)
            receipt["source"] = "simulator-camera"
            #else
            receipt["source"] = "device-camera"
            #endif
        }
        try JSONSerialization.data(withJSONObject: receipt, options: .sortedKeys).write(to: file, options: .atomic)
    }

    static func capturedNickname(for id: UUID) -> String? {
        let folder = directory.appendingPathComponent(id.uuidString, isDirectory: true)
        return (try? readEntry(in: folder, expectedID: id))?.capturedNickname
    }

    /// Older builds kept one verified motion and a receipt. They did not retain camera video or 2D observations.
    static func importLastSwingIfNeeded(packageRelease: String, samples: [FilmRoomSample],
                                        directory: URL = SwingLibrary.directory) throws {
        struct Identity: Decodable {
            let runID: UUID
            let createdAt: String
            let mode: String
            let source: String
            let packageRelease: String
        }
        let files = FileManager.default
        let marker = directory.appendingPathComponent("legacy-import-v1")
        guard !packageRelease.isEmpty else { return }
        try prepareDirectory(directory)
        guard !files.fileExists(atPath: marker.path) else { return }
        if SavedReelSwing.isAvailable {
            let legacy = SavedReelSwing.directory
            let successful = legacy.appendingPathComponent("last-success.json")
            let receipt = files.fileExists(atPath: successful.path) ? successful : legacy.appendingPathComponent("latest.json")
            let data = try Data(contentsOf: receipt)
            if let identity = try? JSONDecoder().decode(Identity.self, from: data),
               let date = ISO8601DateFormatter().date(from: identity.createdAt) {
                let isCamera = identity.mode == "live-camera-end-of-input"
                let sample = isCamera ? nil : samples.first { $0.file == identity.source }
                let isFilmRoom = identity.mode == "saved-video-postcapture-proxy" && sample != nil
                let folder = directory.appendingPathComponent(identity.runID.uuidString, isDirectory: true)
                if (isCamera || isFilmRoom) && !files.fileExists(atPath: folder.path), !identity.packageRelease.isEmpty,
                   let (saved, _) = try? SavedReelSwing.load(release: identity.packageRelease) {
                    guard try Data(contentsOf: receipt) == data else {
                        throw BenchmarkFailure("The last saved swing changed while the library was opening.")
                    }
                    let times = saved.motion.time_seconds
                    let entry = Entry(id: identity.runID, capturedAt: date, title: sample?.title ?? "Camera swing",
                                      battingSide: saved.battingSide, source: isCamera ? .camera : .filmRoom,
                                      frameCount: saved.frameCount, duration: times[times.count - 1] - times[0],
                                      hasVideo: false, packageRelease: identity.packageRelease, sampleID: sample?.id,
                                      sampleSHA256: sample?.sha256, sourceFile: saved.source, schemaVersion: 1)
                    _ = try publish(entry, directory: directory) { staged in
                        try JSONEncoder().encode(saved.motion).write(to: staged.appendingPathComponent("motion.json"))
                    }
                }
            }
        }
        try Data().write(to: marker, options: .atomic)
    }

    static func load(_ entry: Entry, samples: [FilmRoomSample], directory: URL = SwingLibrary.directory) throws -> BenchmarkCompletion {
        let folder = directory.appendingPathComponent(entry.id.uuidString, isDirectory: true)
        let stored = try readEntry(in: folder, expectedID: entry.id)
        let decoder = JSONDecoder()
        let motion = try decoder.decode(BenchmarkMotion.self, from: Data(contentsOf: folder.appendingPathComponent("motion.json")))
        let videoURL: URL?
        if !stored.hasVideo {
            videoURL = nil
        } else if stored.source == .camera {
            guard let movie = cameraMovieURL(for: stored, directory: directory) else {
                throw BenchmarkFailure("The movie for this camera swing is missing.")
            }
            videoURL = movie
        } else {
            // A newer app may replace a bundled clip. Its old reconstruction can still replay in 3D.
            videoURL = samples.first { $0.id == stored.sampleID && $0.sha256 == stored.sampleSHA256 }?.url
        }
        let replay = try videoURL.map { movie in
            let tracking = try decoder.decode(Tracking.self, from: Data(contentsOf: folder.appendingPathComponent("tracking.json")))
            try tracking.validate(frameCount: stored.frameCount)
            return SwingVideoReplay(url: movie, frames: tracking.frames, aspectRatio: tracking.aspectRatio)
        }
        return BenchmarkCompletion(motion: motion, origin: CACurrentMediaTime(), metrics: [:],
            frameCount: stored.frameCount, mode: stored.source == .camera ? "live-camera-end-of-input" : "saved-video-postcapture-proxy",
            warmth: "saved-reconstruction", source: stored.sourceFile, battingSide: stored.battingSide,
            videoReplay: replay, capturedNickname: stored.capturedNickname)
    }

    static func challenge(for entry: Entry, directory: URL = SwingLibrary.directory) -> Challenge? {
        if let challenge = entry.challenge { return challenge }
        // Earlier camera receipts stored the chosen reference only in the analysis sidecar.
        struct Analysis: Decodable {
            let captureID: UUID
            let targetReferenceID: String
            let catalogVersion: String
        }
        let file = directory.appendingPathComponent(entry.id.uuidString).appendingPathComponent("analysis.json")
        guard let data = try? Data(contentsOf: file), let analysis = try? JSONDecoder().decode(Analysis.self, from: data),
              analysis.captureID == entry.id else { return nil }
        return Challenge(referenceID: analysis.targetReferenceID, versionID: analysis.catalogVersion)
    }

    static func savedEntry(id: UUID, directory: URL = SwingLibrary.directory) throws -> Entry? {
        let folder = directory.appendingPathComponent(id.uuidString, isDirectory: true)
        guard FileManager.default.fileExists(atPath: folder.path) else { return nil }
        return try readEntry(in: folder, expectedID: id)
    }

    private static func readEntry(in folder: URL, expectedID: UUID) throws -> Entry {
        let data = try Data(contentsOf: folder.appendingPathComponent("entry.json"))
        let entry = try JSONDecoder().decode(Entry.self, from: data)
        guard entry.id == expectedID, entry.schemaVersion == 1, ["L", "R"].contains(entry.battingSide),
              entry.frameCount >= 2, entry.duration.isFinite, entry.duration > 0 else {
            throw BenchmarkFailure("This saved swing has an invalid library receipt.")
        }
        return entry
    }
}
