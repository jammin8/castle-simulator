import Foundation

@main struct SiteCheck {
    static func main() {
        let faults = Site.faults()
        faults.forEach { print($0) }
        for z in Site.zones { print(z.id, z.name, "plan", z.height, "ground", (Site.height(z.at.x, z.at.z) * 10).rounded() / 10) }
        print(faults.isEmpty ? "site is consistent" : "FAILED")
        exit(faults.isEmpty ? 0 : 1)
    }
}
