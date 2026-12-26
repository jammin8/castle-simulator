import Foundation

@main
struct ValleyBend {
    static func main() {
        let bent = Site.walls.contains { $0.ring == .outer && $0.legs.count > 1 }
        print("outer walls bent today: \(bent)", Site.walls.filter { $0.ring == .outer }.map { $0.legs.count })
        exit(bent ? 1 : 0)
    }
}
