#if SWING_DESIGN
import AVKit
import SwiftUI

enum BallparkPalette {
    static let background = Color(red: 0.043, green: 0.090, blue: 0.137)
    static let panel = Color(red: 0.080, green: 0.125, blue: 0.196)
    static let border = Color(red: 0.272, green: 0.329, blue: 0.396)
    static let selected = Color(red: 0.125, green: 0.204, blue: 0.329)
    static let accent = Color(red: 0.608, green: 0.796, blue: 0.949)
    static let orange = Color(red: 0.984, green: 0.408, blue: 0.133)
    static let secondary = Color(red: 0.765, green: 0.812, blue: 0.875)
}

struct BallparkSideConfirmation: View {
    let capture: SwingLibrary.PendingBattingSideCapture
    let confirm: (SwingBattingSide) -> Void
    let later: () -> Void
    @State private var player: AVPlayer?

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            let layout = wide ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(spacing: 20))
            ScrollView {
                layout {
                    VideoPlayer(player: player)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .frame(maxWidth: wide ? geometry.size.width * 0.44 : 500)
                        .accessibilityLabel("Original swing video")
                    VStack(alignment: .leading, spacing: 12) {
                        if let issue = capture.trackingIssue {
                            Text("Your original video is saved")
                                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            Text(issue).foregroundStyle(BallparkPalette.secondary)
                                .accessibilityIdentifier("pendingTrackingIssue")
                        } else {
                            Text("Which side did you bat from?")
                                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            Text("Your video is saved. Choose the side you used for this swing to continue processing.")
                                .foregroundStyle(BallparkPalette.secondary)
                            HStack(spacing: 10) {
                                sideButton(.left, title: "Left-handed")
                                sideButton(.right, title: "Right-handed")
                            }
                        }
                        Button(capture.trackingIssue == nil ? "Decide later" : "Done", action: later)
                            .frame(minHeight: 44)
                            .accessibilityHint("Keep this video in Swing Library")
                            .accessibilityIdentifier("pendingSideLater")
                    }
                    .frame(maxWidth: 500, alignment: .leading)
                }
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .background(BallparkPalette.background.ignoresSafeArea())
        .foregroundStyle(.white)
        .tint(BallparkPalette.accent)
        .presentationDragIndicator(.visible)
        .onAppear { player = AVPlayer(url: capture.movieURL) }
        .onDisappear { player?.pause(); player = nil }
    }

    private func sideButton(_ side: SwingBattingSide, title: String) -> some View {
        Button { confirm(side) } label: {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .foregroundStyle(BallparkPalette.background)
        .accessibilityIdentifier("confirmBattingSide-" + side.rawValue)
    }
}

struct BallparkWelcome: View {
    let onStart: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            let inset: CGFloat = wide ? 40 : 26
            VStack(alignment: .leading, spacing: 0) {
                Image("SwingMetsLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: wide ? 50 : 60, height: wide ? 50 : 60)
                    .accessibilityLabel("New York Mets")
                Spacer(minLength: 10)
                VStack(alignment: .leading, spacing: -6) {
                    Text("Swing like")
                    HStack(spacing: 8) {
                        Text("a")
                        Text("Met.").foregroundStyle(BallparkPalette.orange)
                    }
                }
                .font(.system(size: wide ? 52 : min(66, geometry.size.width * 0.16), weight: .heavy))
                .tracking(-3)
                .foregroundStyle(.white)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Swing like a Met.")
                .accessibilityAddTraits(.isHeader)
                Button(action: onStart) {
                    Text("Get Started".uppercased())
                        .font(.headline.weight(.heavy))
                        .frame(maxWidth: wide ? 240 : .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .accessibilityIdentifier("designGetStarted")
                .padding(.top, wide ? 12 : 20)
            }
            .padding(.horizontal, inset)
            .padding(.top, wide ? 14 : 12)
            .padding(.bottom, wide ? 4 : 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                GeometryReader { canvas in
                    let photoHeight = canvas.size.height * (wide ? 1 : 0.74)
                    let photoWidth = max(canvas.size.width, photoHeight * 1.5)
                    ZStack(alignment: .topLeading) {
                        BallparkPalette.background
                        Image("SwingHero")
                            .resizable()
                            .scaledToFill()
                            .frame(width: photoWidth, height: photoHeight)
                            .clipped()
                            .offset(x: (canvas.size.width - photoWidth) * 0.67)
                        if wide {
                            LinearGradient(colors: [BallparkPalette.background.opacity(0.98),
                                                    BallparkPalette.background.opacity(0.60), .clear],
                                           startPoint: .leading, endPoint: .trailing)
                        } else {
                            LinearGradient(stops: [.init(color: .clear, location: 0.22),
                                                   .init(color: BallparkPalette.background.opacity(0.22), location: 0.46),
                                                   .init(color: BallparkPalette.background, location: 0.74)],
                                           startPoint: .top, endPoint: .bottom)
                        }
                    }
                    .frame(width: canvas.size.width, height: canvas.size.height, alignment: .topLeading)
                    .clipped()
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
        }
    }
}

struct BallparkProfileForm: View {
    @Binding var name: String
    let onContinue: () -> Void
    @FocusState private var editingName: Bool

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                nameField
                    .frame(maxWidth: 640)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                editingName = false
                onContinue()
            } label: {
                Text("Continue".uppercased())
                    .font(.headline.weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(canContinue ? .white : BallparkPalette.secondary.opacity(0.64))
            .disabled(!canContinue)
            .accessibilityIdentifier("designContinue")
            .background(BallparkPalette.background)
        }
    }

    private var canContinue: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionLabel("Name")
            TextField("Name", text: $name, prompt: Text(""))
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($editingName)
                .onSubmit { editingName = false }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(BallparkPalette.background)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(editingName ? BallparkPalette.accent : BallparkPalette.border)
                }
                .accessibilityIdentifier("designName")
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.heavy))
            .tracking(0.6)
            .foregroundStyle(.white)
            .accessibilityAddTraits(.isHeader)
    }
}

struct BallparkGamePicker: View {
    let onChallenge: () -> Void
    let onFindMatch: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            let layout = wide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
            let height = wide ? max(150, geometry.size.height - 24) : max(155, (geometry.size.height - 36) / 2)
            ScrollView {
                layout {
                    gameCard(title: "Match a Met", art: "SwingChallenge", height: height,
                             identifier: "designChallenge", action: onChallenge)
                    gameCard(title: "Find your Match", art: "SwingFindMatch", height: height,
                             identifier: "designFindMatch", action: onFindMatch)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func gameCard(title: String, art: String, height: CGFloat, identifier: String,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { geometry in
                    Image(art)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .accessibilityHidden(true)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.76)], startPoint: .center, endPoint: .bottom)
                Text(title)
                    .font(.system(size: height < 210 ? 34 : 46, weight: .heavy))
                    .tracking(-2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: title == "Find your Match" ? 235 : .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                    .padding(18)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(BallparkPalette.border) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }
}

struct BallparkCaptureGuide: View {
    let onRecord: () -> Void
    let onLibrary: () -> Void

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("How to record your swing".uppercased())
                            .font(.caption.weight(.heavy))
                            .tracking(0.7)
                            .accessibilityAddTraits(.isHeader)
                        instruction("Turn your phone sideways.")
                        instruction("Film from the open side with your full body and bat in view.")
                        instruction("Get into your stance during the countdown. Swing when the camera flashes twice or the screen shows REC, then hold your finish.")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(BallparkPalette.panel, in: RoundedRectangle(cornerRadius: 13))
                    .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(BallparkPalette.border.opacity(0.55)) }
                    HStack(spacing: 10) {
                        actionButton("Record a Swing", symbol: "camera", identifier: "designRecord",
                                     primary: true, action: onRecord)
                        actionButton("Swing Library", symbol: "rectangle.stack", identifier: "designLibrary",
                                     primary: false, action: onLibrary)
                    }
                }
                .frame(maxWidth: 510)
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func instruction(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .foregroundStyle(BallparkPalette.secondary)
    }

    private func actionButton(_ title: String, symbol: String, identifier: String, primary: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title2).accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.bold)).multilineTextAlignment(.center)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 76)
            .foregroundStyle(primary ? BallparkPalette.background : .white)
            .background(primary ? BallparkPalette.accent : BallparkPalette.panel,
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(BallparkPalette.border.opacity(0.70)) }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}
#endif
