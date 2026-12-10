#if SWING_DESIGN
import SwiftUI
import UIKit

// The fan chooses a player. A switch hitter's reference is resolved after the swing.
private extension MetsMatchLibrary {
    func ballparkRoster() -> [MetsMatchPlayer] {
        let featured = ["Francisco Lindor", "Juan Soto", "Brett Baty",
                        "Francisco Alvarez", "Marcus Semien", "Bo Bichette"]
        let ranks = Dictionary(uniqueKeysWithValues: featured.enumerated().map { ($1, $0) })
        let groups = Dictionary(grouping: players, by: \.playerID)
        return groups.values.compactMap(\.first).sorted { lhs, rhs in
            let leftRank = ranks[lhs.name.folding(options: .diacriticInsensitive, locale: .current)] ?? featured.count
            let rightRank = ranks[rhs.name.folding(options: .diacriticInsensitive, locale: .current)] ?? featured.count
            if leftRank != rightRank { return leftRank < rightRank }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}

struct BallparkPlayerPicker: View {
    let library: MetsMatchLibrary
    let onPick: (MetsMatchPlayer) -> Void

    var body: some View {
        GeometryReader { geometry in
            let twoColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
            let widerColumns = [GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 12)]
            ScrollView {
                LazyVGrid(columns: geometry.size.width < 540 ? twoColumns : widerColumns, spacing: 12) {
                    ForEach(library.ballparkRoster(), id: \.playerID) { player in
                        Button { onPick(player) } label: {
                            BallparkPlayerCard(player: player)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(player.name)
                        .accessibilityIdentifier("designPlayer-\(player.playerID)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .background(BallparkPalette.background)
    }
}

private struct BallparkPlayerCard: View {
    let player: MetsMatchPlayer
    @State private var portrait: UIImage?

    var body: some View {
        let surname = player.name.split(separator: " ").last.map(String.init) ?? player.name
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        shape.fill(BallparkPalette.panel)
            .aspectRatio(1.24, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    if let portrait {
                        Image(uiImage: portrait)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                            .clipped()
                    } else {
                        Image(systemName: "person.fill")
                            .resizable().scaledToFit()
                            .foregroundStyle(BallparkPalette.secondary)
                            .padding(22)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                }
                .accessibilityHidden(true)
            }
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.40),
                                       .init(color: BallparkPalette.background.opacity(0.24), location: 0.62),
                                       .init(color: BallparkPalette.background.opacity(0.96), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                Text(surname)
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.85)
                    .padding(.horizontal, 12).padding(.bottom, 9)
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(BallparkPalette.border, lineWidth: 1) }
            .contentShape(shape)
            .task(id: player.portraitURL) {
                portrait = player.portraitURL.flatMap { UIImage(contentsOfFile: $0.path) }
            }
    }
}

struct BallparkLeaderboard: View {
    let library: MetsMatchLibrary
    @ObservedObject var standings: FavoriteMetStandings
    @Binding var referenceID: String
    let onChallenge: (MetsMatchPlayer) -> Void

    var body: some View {
        let roster = library.ballparkRoster()
        let selectedPlayerID = library.players.first { $0.id == referenceID }?.playerID
        ScrollView {
            if let player = roster.first(where: { $0.playerID == selectedPlayerID }) ?? roster.first {
                VStack(alignment: .leading, spacing: 16) {
                    Menu {
                        ForEach(roster, id: \.playerID) { choice in
                            Button { referenceID = choice.id } label: {
                                if player.playerID == choice.playerID {
                                    Label(choice.name, systemImage: "checkmark")
                                } else {
                                    Text(choice.name)
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Text(player.name).font(.headline)
                            Spacer()
                            Image(systemName: "chevron.down").font(.caption.bold())
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(minHeight: 46)
                        .background(BallparkPalette.panel, in: RoundedRectangle(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(BallparkPalette.border) }
                    }
                    .accessibilityLabel("Choose a Met")
                    .accessibilityValue(player.name)
                    .accessibilityIdentifier("designLeaderboardPicker")

                    if let error = standings.storageError {
                        Text(error).foregroundStyle(BallparkPalette.secondary)
                    } else {
                        scores(for: player)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: 660)
                .frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(.white)
        .background(BallparkPalette.background)
    }

    private func scores(for player: MetsMatchPlayer) -> some View {
        let rows = standings.combinedBoard(for: player.playerID, in: library)
        return VStack(spacing: 0) {
            HStack {
                Text("Rank").frame(width: 42, alignment: .leading)
                Text("Name")
                Spacer()
                Text("Match")
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(BallparkPalette.secondary)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(BallparkPalette.panel)
            Divider().overlay(BallparkPalette.border)
            if rows.isEmpty {
                VStack(spacing: 14) {
                    Text("No scores on this iPhone yet.")
                        .font(.subheadline)
                        .foregroundStyle(BallparkPalette.secondary)
                    Button { onChallenge(player) } label: {
                        Text("Try to Match").font(.headline)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20).frame(minHeight: 44)
                            .background(BallparkPalette.selected, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("designLeaderboardChallenge")
                }
                .frame(maxWidth: .infinity).padding(.vertical, 28)
            } else {
                ForEach(rows) { row in
                    HStack {
                        Text("\(row.rank)").monospacedDigit()
                            .foregroundStyle(row.rank == 1 ? BallparkPalette.orange : BallparkPalette.secondary)
                            .frame(width: 42, alignment: .leading)
                        Text(row.participant.name).lineLimit(2)
                        Spacer(minLength: 12)
                        Text("\(row.best.percent)%")
                            .monospacedDigit().foregroundStyle(BallparkPalette.accent)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).frame(minHeight: 46)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("designLeaderboardRow-" + row.id.uuidString)
                    if row.id != rows.last?.id { Divider().overlay(BallparkPalette.border) }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(BallparkPalette.border) }
    }


}
#endif
