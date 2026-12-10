import SwiftUI
import QuartzCore

/// One challenge round. Switching comparison partners never changes the scored target.
struct FavoriteMetComparison: View {
    let motion: BenchmarkMotion
    let battingSide: String
    let target: MetsMatchPlayer
    let targetScore: Double
    let overall: MetsMatchResult
    let postedNickname: String?
    let personalBest: Double?
    @ObservedObject var competition: FavoriteMetCompetition
    let sharedAttempt: ChallengeAttempt?
    let sharedBoard: Bool
    let participants: [ChallengeParticipant]
    let ineligibilityReason: String?
    let onSaveReplay: () async throws -> Void
    let onPostScore: (String) throws -> Void
    let onBack: () -> Void
    let onRetry: () -> Void
    var onFirst3D: ((Double, Double, Double, ReplayRig) -> Void)?

    @State private var showingClosest = false
    @State private var portrait: UIImage?
    @State private var choosingNickname = false
    @State private var savingReplay = false
    @State private var replaySaved = false
    @State private var saveError: String?
    private let blue = Color(red: 0.47, green: 0.77, blue: 1)

    private var reference: MetsMatchPlayer { showingClosest ? overall.winner : target }
    private var isClosest: Bool { target.id == overall.winner.id }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                MatchStoryBackButton(action: onBack)
                if let portrait {
                    Image(uiImage: portrait)
                        .resizable().scaledToFill().frame(width: 36, height: 36)
                        .background(.white.opacity(0.08)).clipShape(Circle())
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Your match to").font(.caption2).foregroundStyle(.secondary)
                    Text(target.name).font(.headline).lineLimit(1)
                }
                Text("\(Int((targetScore * 100).rounded()))%")
                    .font(.system(size: 27, weight: .heavy, design: .rounded)).foregroundStyle(blue)
                    .accessibilityIdentifier("favoriteTargetPercent")
                Spacer(minLength: 4)
                if let sharedAttempt {
                    competitionStanding(sharedAttempt)
                } else if let personalBest {
                    Text("Personal best \(Int((personalBest * 100).rounded()))%")
                        .font(.subheadline.bold()).accessibilityIdentifier("favoriteTargetStanding")
                }
            }
            .padding(.trailing, 14).frame(height: 52)

            HStack(spacing: 8) {
                if isClosest {
                    Label("Also your closest Met", systemImage: "checkmark")
                        .font(.caption.weight(.semibold)).foregroundStyle(blue)
                } else {
                    Text("Closest Met · \(overall.winner.name) \(overall.percent)%").lineLimit(1)
                    Button(showingClosest ? "Back to target" : "Compare") {
                        showingClosest.toggle()
                    }
                    .buttonStyle(.plain).foregroundStyle(blue).fontWeight(.bold)
                    .padding(.horizontal, 6).frame(minHeight: 32)
                    .accessibilityLabel(showingClosest ? "Compare with target \(target.name)" :
                                            "Compare with closest Met \(overall.winner.name)")
                    .accessibilityIdentifier("compareClosestFavoriteChallenge")
                }
                Spacer()
            }
            .frame(minHeight: 32).font(.caption).padding(.horizontal, 16)
            .background(.white.opacity(0.045))

            FavoriteMetReplayPair(motion: motion, battingSide: battingSide, overall: overall,
                                  reference: reference, username: postedNickname ?? "Guest",
                                  onFirst3D: showingClosest ? nil : onFirst3D)
                .id(reference.id)
            if let reason = ineligibilityReason {
                Text("This swing didn’t qualify for the board. \(reason)").font(.caption).foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("arcadeIneligible")
            }
            resultActions
        }
        .foregroundStyle(.white)
        .background(Color(red: 0.043, green: 0.075, blue: 0.11).ignoresSafeArea())
        .preferredColorScheme(.dark).statusBarHidden(true)
        .sheet(isPresented: $choosingNickname) {
            ArcadePostScoreSheet(targetName: target.name, percent: Int((targetScore * 100).rounded()),
                                 participants: participants, sharedBoard: sharedBoard,
                                 post: onPostScore)
        }
        .alert("Couldn’t save replay", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) { Button("OK") { saveError = nil } } message: { Text(saveError ?? "") }
        .onAppear {
            if let url = target.portraitURL { portrait = UIImage(contentsOfFile: url.path) }
        }
        .task(id: sharedAttempt?.swingID) {
            guard let attempt = sharedAttempt, let playerID = attempt.globalBoardPlayerID,
                  competition.isConfigured else { return }
            await competition.refresh(referenceID: playerID, versionID: attempt.versionID)
        }
    }

    private var resultActions: some View {
        HStack(spacing: 12) {
            Button("Swing Again", action: onRetry)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("retryFavoriteChallenge")
            Button(replaySaved ? "Saved to Library" : "Save Replay") {
                savingReplay = true
                Task {
                    defer { savingReplay = false }
                    do {
                        try await onSaveReplay()
                        replaySaved = true
                    } catch { saveError = error.localizedDescription }
                }
            }
            .buttonStyle(.bordered)
            .disabled(savingReplay || replaySaved)
            .accessibilityIdentifier(replaySaved ? "arcadeSavedReplay" : "arcadeSaveReplay")
            if let nickname = postedNickname {
                Label(nickname, systemImage: "checkmark.circle.fill")
                    .lineLimit(1)
                    .foregroundStyle(blue)
                    .accessibilityLabel("Score saved as \(nickname)")
                    .accessibilityIdentifier("arcadePostedName")
            } else {
                Button("Post Score") { choosingNickname = true }
                    .buttonStyle(.bordered)
                    .disabled(ineligibilityReason != nil)
                    .accessibilityIdentifier("arcadePostScore")
            }
        }
        .font(.subheadline.bold())
        .frame(maxWidth: .infinity, minHeight: 48)
        .padding(.horizontal, 12)
        .background(.white.opacity(0.05))
    }

    private func competitionStanding(_ attempt: ChallengeAttempt) -> some View {
        let standing = competition.rows(for: target.playerID, versionID: attempt.versionID)
            .first { $0.participantID == attempt.participantID }
        return VStack(alignment: .trailing, spacing: 2) {
            if let standing, standing.score >= attempt.cosine {
                Text("Best \(standing.percent)%").font(.subheadline.bold())
                Text("#\(standing.rank) on leaderboard").font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("Leaderboard").font(.subheadline.bold())
                Text(competition.status ?? (competition.isConfigured ? "Updating standings…" : "Standings unavailable"))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }.accessibilityIdentifier("favoriteCompetitionStanding")
    }
}

/// Choosing a name only prepares the confirmation. The final button records the score.
private struct ArcadePostScoreSheet: View {
    let targetName: String
    let percent: Int
    let participants: [ChallengeParticipant]
    let sharedBoard: Bool
    let post: (String) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var reviewingName: String?
    @State private var error: String?
    @FocusState private var editingName: Bool

    private var trimmedName: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(reviewingName == nil ? "Choose your nickname" : "Confirm your score")
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("arcadeCancelPost")
                }
                if let name = reviewingName {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(name).font(.title2.bold())
                        Text("\(percent)% match to \(targetName)").font(.headline.monospacedDigit())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("arcadePostSummary")
                    Text(sharedBoard
                        ? "Other players on this Mets leaderboard will see your nickname and score."
                        : "Players on this iPhone will see your nickname and score on this Met’s board.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button("Post Score") {
                            do { try post(name); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                        .buttonStyle(.borderedProminent).accessibilityIdentifier("arcadeConfirmScore")
                        Button("Change nickname") { reviewingName = nil; error = nil }
                            .buttonStyle(.bordered).accessibilityIdentifier("arcadeEditNickname")
                    }
                } else {
                    TextField("Initials or nickname", text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.words).autocorrectionDisabled()
                        .submitLabel(.done).focused($editingName)
                        .onSubmit { editingName = false }
                        .accessibilityIdentifier("arcadeNickname")
                    Button("Review score") {
                        // Match the existing profile’s spelling when a fan types its nickname.
                        let savedName = participants.first { $0.name.caseInsensitiveCompare(trimmedName) == .orderedSame }
                        review(savedName?.name ?? trimmedName)
                    }
                    .disabled(trimmedName.isEmpty).buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("arcadeReviewScore")
                    if !participants.isEmpty {
                        Text("Saved on this iPhone").font(.headline)
                        ForEach(participants) { player in
                            Button { review(player.name) } label: {
                                HStack {
                                    Text(player.name)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption.bold())
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("arcadeChoosePlayer-" + player.id.uuidString)
                        }
                    }
                }
                if let error {
                    Text(error).font(.subheadline).foregroundStyle(.orange)
                }
            }
            .padding(20)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    private func review(_ name: String) {
        editingName = false
        error = nil
        reviewingName = name
    }
}

private struct FavoriteMetReplayPair: View {
    let motion: BenchmarkMotion
    let battingSide: String
    let overall: MetsMatchResult
    let reference: MetsMatchPlayer
    let username: String
    let onFirst3D: ((Double, Double, Double, ReplayRig) -> Void)?

    @Environment(\.scenePhase) private var scenePhase
    @State private var overlay = false
    @State private var timeline: MatchOverlayTimeline?
    @State private var ready = false
    @State private var error: String?
    @State private var playing = false
    @State private var scrubbing = false
    @State private var startTime: CFTimeInterval = 0
    @State private var pausedAt: CFTimeInterval? = 0
    @State private var resetOrbitID = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if let error {
                    ContentUnavailableView("Comparison unavailable", systemImage: "figure.baseball",
                                           description: Text(error))
                } else {
                    MatchReelScene(motion: motion, battingSide: battingSide, match: overall,
                                   phase: .comparison, startTime: startTime, pausedAt: pausedAt, split: !overlay,
                                   onReady: { ready = true }, onError: { error = $0 },
                                   onTimeline: { timeline = $0 },
                                   resetOrbitID: resetOrbitID, comparisonReference: reference,
                                   onFirst3D: onFirst3D)
                    if !overlay {
                        Rectangle().fill(.white.opacity(0.12)).frame(width: 1).allowsHitTesting(false)
                    }
                    HStack {
                        stageLabel(username.isEmpty ? "You" : username, color: .white)
                        Spacer()
                        let isMirrored = reference.side != battingSide
                        stageLabel(reference.name + (isMirrored ? " · Mirrored" : ""),
                                   color: Color(red: 0.47, green: 0.77, blue: 1))
                    }
                    .padding(.horizontal, 12).padding(.top, 6).allowsHitTesting(false)
                    if !ready {
                        ProgressView("Loading swings").frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 10) {
                Button {
                    playing.toggle()
                    reconcileClock()
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 42, height: 44)
                }
                .disabled(!ready).accessibilityLabel(playing ? "Pause comparison" : "Play comparison")
                .accessibilityIdentifier("favoriteComparisonPlay")
                if let timeline, ready {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: pausedAt != nil)) { _ in
                        let now = pausedAt ?? CACurrentMediaTime()
                        let seconds = timeline.seconds(after: now - startTime)
                        HStack(spacing: 8) {
                            Text(String(format: "%.2f s", seconds))
                                .font(.caption2.monospacedDigit()).frame(width: 48, alignment: .leading)
                                .accessibilityHidden(true)
                            ComparisonSeekSlider(seconds: seconds, duration: timeline.duration, tint: .systemBlue,
                                                 seek: { position in
                                startTime = (pausedAt ?? CACurrentMediaTime()) - timeline.elapsed(for: position)
                            }, editingChanged: { editing in
                                scrubbing = editing
                                reconcileClock()
                            })
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                } else { Spacer() }
                Button {
                    overlay.toggle()
                } label: {
                    Label(overlay ? "Side by side" : "Overlay",
                          systemImage: overlay ? "rectangle.split.2x1" : "square.2.layers.3d")
                        .font(.subheadline.weight(.semibold)).frame(minWidth: 100, minHeight: 44)
                }
                .disabled(!ready).accessibilityIdentifier("favoriteComparisonOverlay")
                Button { resetOrbitID += 1 } label: {
                    Image(systemName: "view.3d").frame(width: 42, height: 44)
                }
                .disabled(!ready).accessibilityLabel("Reset camera").accessibilityIdentifier("favoriteComparisonResetOrbit")
            }
            .buttonStyle(.plain).padding(.horizontal, 12).frame(height: 48)
        }
        .onChange(of: scenePhase) { _, _ in reconcileClock() }
    }

    private func stageLabel(_ name: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(name).font(.caption.weight(.semibold)).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 4).background(.black.opacity(0.45), in: Capsule())
    }

    private func reconcileClock() {
        let now = CACurrentMediaTime()
        if playing && !scrubbing && scenePhase == .active {
            if let pausedAt {
                startTime += now - pausedAt
                self.pausedAt = nil
            }
        } else if pausedAt == nil { pausedAt = now }
    }
}
