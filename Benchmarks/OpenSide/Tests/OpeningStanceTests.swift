#if SWING_DESIGN && STANCE_ESTIMATOR_STANDALONE
import Foundation

// The standalone runner compiles without the private Core ML adapter.
enum SwingBattingSide: String { case left = "L", right = "R" }

@main private enum OpeningStanceTests {
    static func pose(hands: Double, handY: Double = 0.34,
                     mirrored: Bool = false, missingFoot: Bool = false) -> [CGPoint?] {
        var points: [CGPoint?] = [
            .init(x: 0.56, y: 0.30), .init(x: 0.44, y: 0.30), nil, nil,
            .init(x: hands + 0.015, y: handY), .init(x: hands - 0.015, y: handY),
            .init(x: 0.54, y: 0.56), .init(x: 0.46, y: 0.56),
            .init(x: 0.59, y: 0.71), .init(x: 0.41, y: 0.71),
            .init(x: 0.63, y: 0.88), .init(x: 0.37, y: 0.88),
        ]
        if missingFoot { points[10] = nil }
        return mirrored ? points.map { $0.map { CGPoint(x: 1 - $0.x, y: $0.y) } } : points
    }

    static func detect(_ poseForFrame: (Int) -> [CGPoint?]) -> SwingBattingSide? {
        var estimate = BallparkStanceEstimator(clipDuration: 2, aspectRatio: 16.0 / 9)
        for i in 0..<120 {
            estimate.observe(time: 27 + Double(i) / 60, joints: poseForFrame(i))
        }
        return estimate.side
    }

    struct Clip: Decodable {
        struct Video: Decodable { let width: Int; let height: Int }
        let video: Video
        let batting_side: String
        let time_seconds: [Double]
        let xy: [[[Double]]]
        let valid: [[Bool]]
    }

    static func main() throws {
        precondition(detect { _ in pose(hands: 0.41) } == .right)
        precondition(detect { _ in pose(hands: 0.59) } == .left)
        precondition(detect { _ in pose(hands: 0.50) } == nil)
        precondition(detect { _ in pose(hands: 0.41, mirrored: true) } == nil)
        precondition(detect { _ in pose(hands: 0.59, missingFoot: true) } == nil)
        precondition(detect { pose(hands: $0.isMultiple(of: 2) ? 0.41 : 0.59) } == nil)
        precondition(detect { pose(hands: $0 < 50 ? 0.5 : 0.41) } == .right)
        precondition(detect { pose(hands: $0 < 83 ? 0.5 : 0.59) } == nil)
        precondition(detect { pose(hands: $0 < 40 ? 0.41 : 0.59) } == .right)
        precondition(detect { pose(hands: 0.41, missingFoot: $0 < 30) } == nil)
        // Opening mid-swing, then settling on the opposite side in follow-through.
        precondition(detect { i in pose(hands: 0.41 + 0.18 * min(1, Double(i) / 9)) } == nil)
        precondition(detect { i in pose(hands: 0.59, handY: 0.52 - 0.18 * min(1, Double(i) / 9)) } == nil)
        print("Opening-stance regression cases passed.")
        for file in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath: file)
            let clip = try JSONDecoder().decode(Clip.self, from: Data(contentsOf: url))
            precondition(clip.time_seconds.count == clip.xy.count && clip.xy.count == clip.valid.count)
            let duration = clip.time_seconds.last! - clip.time_seconds.first!
            var estimate = BallparkStanceEstimator(clipDuration: duration,
                aspectRatio: Double(clip.video.width) / Double(clip.video.height))
            for (i, t) in clip.time_seconds.enumerated() {
                let points = (0..<12).map { j -> CGPoint? in
                    guard clip.valid[i][j] else { return nil }
                    return CGPoint(x: clip.xy[i][j][0], y: clip.xy[i][j][1])
                }
                estimate.observe(time: t, joints: points)
            }
            precondition(estimate.side?.rawValue == clip.batting_side, "Incorrect or unresolved side in " + url.lastPathComponent)
            print(url.lastPathComponent, estimate.side!.rawValue)
        }
    }
}
#endif
