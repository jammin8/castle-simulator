import Foundation

@main enum NightCheck {
    static func main() {
        do {
            if CommandLine.arguments.contains(where: { $0.hasPrefix("--night") }) { try GreyRun.night() } else { try GreyRun.stills() }
        } catch {
            print("failed:", error)
            exit(1)
        }
    }
}
