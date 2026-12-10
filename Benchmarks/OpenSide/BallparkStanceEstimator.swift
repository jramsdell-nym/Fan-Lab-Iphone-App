#if SWING_DESIGN
import Foundation

/// Consumes the upright, unmirrored RTMPose joints before they are canonicalized for Redshift.
/// The anatomical right ankle is usually on screen-left for *both* open-side stances.
/// It orients the stance. The side where the hitter loads both hands distinguishes R from L.
struct BallparkStanceEstimator {
    private enum Vote { case left, right, centered, unusable }

    private struct Stance {
        let fromFeet: Double
        let fromHips: Double
        let handHeight: Double
        let gripWidth: Double

        var vote: Vote {
            guard (-0.75...0.48).contains(handHeight), gripWidth < 0.6 else { return .unusable }
            if fromFeet <= -0.16 && fromHips <= -0.16 { return .right }
            if fromFeet >= 0.16 && fromHips >= 0.16 { return .left }
            return abs(fromFeet) < 0.16 && abs(fromHips) < 0.16 ? .centered : .unusable
        }
    }

    private static let setupDuration = 0.25
    private static let opening = 0.35
    private static let window = 0.22
    private let lastElapsedTime: Double
    private let aspectRatio: Double
    private var startTime: Double?
    private var previousTime: Double?
    private var startupFrames = 0
    private var centeredFrames = 0
    private var setup: [(time: Double, stance: Stance)] = []
    private var stableSetup: Bool?
    private var recent: [(time: Double, vote: Vote)] = []
    private(set) var side: SwingBattingSide?

    init(clipDuration: Double, aspectRatio: Double) {
        // A hitter may begin with their hands centered and load shortly afterward.
        // Stop before the follow-through, where the hands cross to the other side.
        lastElapsedTime = min(1.25, clipDuration * 0.6)
        self.aspectRatio = aspectRatio
    }

    mutating func observe(time: Double, joints: [CGPoint?]) {
        guard side == nil, time.isFinite, aspectRatio.isFinite, aspectRatio > 0,
              previousTime.map({ time > $0 }) ?? true else { return }
        let start = startTime ?? time
        startTime = start
        let elapsed = time - start
        guard elapsed <= lastElapsedTime else { return }
        if let prior = previousTime, time - prior > 0.11 { recent.removeAll(keepingCapacity: true) }
        previousTime = time
        let stance = measure(joints)
        if stableSetup == nil {
            if elapsed <= Self.setupDuration, let stance { setup.append((elapsed, stance)) }
            if elapsed >= Self.setupDuration {
                stableSetup = hasStableSetup()
                setup.removeAll()
            }
        }
        guard stableSetup != false else { return }
        let vote = stance?.vote ?? .unusable
        if elapsed <= Self.opening {
            startupFrames += 1
            if vote == .centered { centeredFrames += 1 }
        } else if startupFrames < 5 || centeredFrames * 5 < startupFrames * 3 {
            // Only extend the search if we actually observed a neutral opening stance.
            return
        }
        recent.removeAll { time - $0.time > Self.window }
        recent.append((time, vote))
        guard stableSetup == true, recent.count >= 5, let first = recent.first,
              time - first.time >= 0.16 else { return }
        let rights = recent.count { $0.vote == .right }
        let lefts = recent.count { $0.vote == .left }
        // Include missing observations in the denominator. A lone mislabeled or occluded
        // joint must not set the side for every subsequent frame.
        if lefts == 0 && rights >= 5 && rights * 5 >= recent.count * 4 { side = .right }
        if rights == 0 && lefts >= 5 && lefts * 5 >= recent.count * 4 { side = .left }
    }

    // A clip that begins at contact may show a convincing hand position on the
    // *opposite* side a few frames later. Include all measurable early motion,
    // even frames that would be ineligible to vote because the hands are low.
    private func hasStableSetup() -> Bool {
        guard setup.count >= 4, let first = setup.first, let last = setup.last,
              last.time - first.time >= 0.15 else { return false }
        let horizontals = setup.map { $0.stance.fromHips }
        let heights = setup.map { $0.stance.handHeight }.sorted()
        let middle = heights.count / 2
        let medianHeight = (heights[(heights.count - 1) / 2] + heights[middle]) * 0.5
        return horizontals.max()! - horizontals.min()! <= 0.30
            && heights.last! - heights.first! <= 0.40 && medianHeight <= 0.45
            && setup.allSatisfy { $0.stance.gripWidth <= 0.65 }
    }

    private func measure(_ joints: [CGPoint?]) -> Stance? {
        guard joints.count >= 12 else { return nil }
        func usable(_ index: Int) -> CGPoint? {
            guard let p = joints[index], (0...1).contains(p.x), (0...1).contains(p.y) else { return nil }
            return p
        }
        guard let ls = usable(0), let rs = usable(1), let lw = usable(4), let rw = usable(5),
              let lh = usable(6), let rh = usable(7), let lk = usable(8), let rk = usable(9),
              let la = usable(10), let ra = usable(11) else { return nil }
        let shoulderY = (ls.y + rs.y) * 0.5
        let torsoHeight = (lh.y + rh.y) * 0.5 - shoulderY
        let stanceWidth = la.x - ra.x
        guard torsoHeight > 0.025, stanceWidth * aspectRatio >= 0.4 * torsoHeight,
              lk.x > rk.x else { return nil }
        let handHeight = ((lw.y + rw.y) * 0.5 - shoulderY) / torsoHeight
        let hands = (lw.x + rw.x) * 0.5
        let fromFeet = (hands - (la.x + ra.x) * 0.5) / stanceWidth
        let fromHips = (hands - (lh.x + rh.x) * 0.5) / stanceWidth
        return Stance(fromFeet: fromFeet, fromHips: fromHips, handHeight: handHeight,
                      gripWidth: abs(lw.x - rw.x) / stanceWidth)
    }
}
#endif
