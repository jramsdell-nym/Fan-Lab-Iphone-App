#if SWING_DESIGN
import SwiftUI

private enum SwingDesignPage {
    case welcome, profile, games, players, guide, camera, library, leaderboard

    var title: String {
        switch self {
        case .welcome: "Swing like a Met."
        case .profile: "Create Your Profile"
        case .games: "Pick a Game"
        case .players: "Pick a Player"
        case .guide: "Take a Swing"
        case .camera: "Record a Swing"
        case .library: "Swing Library"
        case .leaderboard: "Leaderboard"
        }
    }
}

struct BallparkSwingFlow<NativeSwing: View>: View {
    @ObservedObject var model: BenchmarkModel
    @ViewBuilder let nativeSwing: () -> NativeSwing

    @State private var path: [SwingDesignPage] = []
    @State private var target: MetsMatchPlayer?
    @State private var name = ""
    @State private var profileError: String?
    @AppStorage("swingMatchUsername") private var username = ""
    @AppStorage("favoriteMetBoardReference") private var boardReference = ""

    private var page: SwingDesignPage { path.last ?? .welcome }
    private var isNative: Bool { page == .camera || page == .library }

    var body: some View {
        Group {
            if page == .welcome {
                BallparkWelcome { path.append(.games) }
            } else if isNative {
                nativePage
            } else {
                VStack(spacing: 0) {
                    header
                    pageContent.frame(maxWidth: .infinity, maxHeight: .infinity)
                    tabs
                }
            }
        }
        .foregroundStyle(.white)
        .background { BallparkPalette.background.ignoresSafeArea() }
        .preferredColorScheme(.dark)
        .sheet(item: Binding(get: { model.pendingSideCapture }, set: { pending in
            if pending == nil { model.dismissBattingSideConfirmation() }
        })) { capture in
            BallparkSideConfirmation(capture: capture, confirm: model.confirmBattingSide,
                                     later: model.dismissBattingSideConfirmation)
        }
        .onChange(of: model.inputMode) { _, input in
            // The native challenge replay can return directly to its leaderboard.
            if isNative && input == .leaderboards {
                if let reference = model.lastBoardReferenceID { boardReference = reference }
                path.removeLast()
                path.append(.leaderboard)
            } else if page == .library && input == .camera {
                path.removeLast()
                path.append(.camera)
            }
        }
        .alert("Couldn’t save profile", isPresented: Binding(
            get: { profileError != nil }, set: { if !$0 { profileError = nil } }
        )) { Button("OK") { profileError = nil } } message: {
            Text(profileError ?? "")
        }
    }

    @ViewBuilder private var pageContent: some View {
        switch page {
        case .profile:
            BallparkProfileForm(name: $name, onContinue: saveProfile)
        case .games:
            BallparkGamePicker {
                target = nil
                model.loadMetCatalog()
                path.append(.players)
            } onFindMatch: {
                target = nil
                path.append(.guide)
            }
        case .players, .leaderboard:
            if let catalog = model.metCatalog {
                if page == .players {
                    BallparkPlayerPicker(library: catalog, onPick: pick)
                } else {
                    BallparkLeaderboard(library: catalog, standings: model.standings,
                                        referenceID: $boardReference, onChallenge: pick)
                }
            } else if let message = model.catalogError {
                VStack(spacing: 12) {
                    Text(message).multilineTextAlignment(.center)
                    Button("Try again", action: model.loadMetCatalog)
                        .buttonStyle(.bordered)
                }
                .padding()
            } else {
                ProgressView("Opening the Mets roster…").onAppear { model.loadMetCatalog() }
            }
        case .guide:
            BallparkCaptureGuide(onRecord: record, onLibrary: {
                model.switchInput(.library)
                path.append(.library)
            })
        case .welcome, .camera, .library:
            EmptyView()
        }
    }

    private var nativePage: some View {
        GeometryReader { geometry in
            let waitingToRotate = page == .camera && geometry.size.height > geometry.size.width &&
                !model.busy && model.completion == nil
            VStack(spacing: 0) {
                if !model.busy && model.playbackPage == .capture {
                    HStack(spacing: 8) {
                        backButton
                        Text(page == .camera ? model.challengeTarget?.name ?? page.title : "Take a Swing")
                            .font(.headline)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .background(BallparkPalette.background)
                }
                if waitingToRotate {
                    ContentUnavailableView("Turn your phone sideways", systemImage: "iphone.landscape",
                        description: Text("Keep the hitter’s full body and bat in view."))
                        .accessibilityIdentifier("designRotatePhone")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    nativeSwing()
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text(page.title)
                .font(.system(.title, weight: .heavy))
                .tracking(-1.2)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("designHeading")
            Spacer(minLength: 0)
            backButton
            if page == .profile && !model.standings.participants.isEmpty {
                Menu {
                    Button("New player") { name = "" }
                    ForEach(model.standings.participants) { player in
                        Button(player.name) { name = player.name }
                    }
                } label: {
                    Image(systemName: "person.2").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Choose player profile")
                .accessibilityIdentifier("designChooseProfile")
            } else if page != .profile {
                Button { editProfile() } label: {
                    Image(systemName: "person.crop.circle")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Manage player profiles")
                .accessibilityIdentifier("designEditProfile")
            }
        }
        .padding(.horizontal, 16)
    }

    private var backButton: some View {
        Button(action: back) {
            Image(systemName: "chevron.left").frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
        .accessibilityIdentifier("designBack")
    }

    private var tabs: some View {
        VStack(spacing: 0) {
            Rectangle().fill(BallparkPalette.border).frame(height: 0.5)
            HStack(spacing: 6) {
                tab("Swing", icon: "figure.baseball", selected: page != .leaderboard, id: "designSwingTab") {
                    if page == .leaderboard { back() }
                }
                tab("Leaderboard", icon: "trophy", selected: page == .leaderboard, id: "designLeaderboardTab") {
                    if page != .leaderboard {
                        model.loadMetCatalog()
                        path.append(.leaderboard)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
    }

    private func tab(_ label: String, icon: String, selected: Bool, id: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: icon)
                .font(.subheadline.bold())
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? .white : BallparkPalette.secondary)
                .background(selected ? BallparkPalette.selected : .clear,
                            in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func editProfile() {
        name = model.standings.currentParticipant?.name ?? ""
        path.append(.profile)
    }

    private func saveProfile() {
        do {
            let participant = try model.standings.select(name: name, allowNameOnly: true)
            username = participant.name
            path.removeLast()
        } catch {
            profileError = error.localizedDescription
        }
    }

    private func pick(_ player: MetsMatchPlayer) {
        target = player
        path.append(.guide)
    }

    private func record() {
        if let target { model.startChallenge(target) }
        else {
            model.endChallenge()
            model.switchInput(.camera)
        }
        path.append(.camera)
        model.preparePreview(requestPermission: true)
    }

    private func back() {
        guard !path.isEmpty, !model.busy else { return }
        if isNative { model.switchInput(.library) }
        path.removeLast()
    }
}
#endif
