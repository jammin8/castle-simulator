import Foundation

enum SoundCue: String, CaseIterable {
    case swordClash, shieldImpact, armorHit, bodyFall
    case bowVolley, arrowFlight, arrowImpact
    case marchArmor, warCry, painCry, warHorn
    case ramImpact, gateBreak, stoneImpact, wallCollapse, rubbleSettle
    case catapultCreak, catapultRelease, boulderFlight
    case thunderNear, thunderFar, oilIgnite, woodBreak, footstepStone
}

enum AmbientBed: String, CaseIterable {
    case rain, wind, torchFire, distantBattle, keepInterior
}

enum ScoreLayer: String, CaseIterable {
    case dread, march, battle, desperation, victory, defeat
}

struct StereoClip {
    var left: [Float]
    var right: [Float]
    var sampleRate: Double
}
