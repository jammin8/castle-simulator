enum Reason: String, Codable, Sendable {
    case tooFew, tooTired, noArrows, noStones, noTimber, noLadders, watched, underFire, tooSteep, tooWet, tooNarrow, noWay, cutOff, breaking, alreadyDone, notOurs
    case notYet, tooFar, unseen, lost, over
}
