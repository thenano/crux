/// Fixed equipment list shipped with the exercise library. Users toggle items; they can't add new ones.
public enum Equipment: String, CaseIterable, Codable, Sendable {
    case boulderWall, ropeWall, systemBoard, sprayWall, campusBoard
    case hangboard, liftBlock, pinchBlock, portableHangboard
    case pullUpBar, rings, dipBars, bench
    case dumbbells, kettlebell, barbell, weightVest, resistanceBand
    case foamRoller, mat, wristRoller, fingerExtensor
}
