import Cocoa
@testable import vesper

setbuf(stdout, nil)
let job = CommandLine.arguments.dropFirst().first ?? "help"
if !["proof", "stuck", "help", "sheets", "tale"].contains(job), !Stand.lane {
  print("\(job) plays the game: run it with Tools/qa/show.sh <build> \(job), which waits for the picture lane and for quiet windows")
  exit(64)
}
if ["motion", "fog", "film", "people", "hands", "camera", "listen"].contains(job) { _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited) }
switch job {
case "motion": MotionProbe.run()
case "proof": Proof.run()
case "stuck": Stuck.run()
case "tale": Tale.run()
case "fog": Fog.run()
case "film": Film.run()
case "people": Folk.run()
case "hands":
  #if JOINED
  Inputs.run()
  #else
  Hands.run()
  #endif
case "camera": Camera.run()
case "listen": try Listen.run()
case "cycle": MainActor.assumeIsolated { Lab.cycle() }
case "restarts": MainActor.assumeIsolated { Lab.restarts() }
case "veil": MainActor.assumeIsolated { Veil.run() }
case "steady": MainActor.assumeIsolated { Lab.steady() }
case "night": MainActor.assumeIsolated { Lab.night() }
case "windows": MainActor.assumeIsolated { Lab.windows() }
case "smooth": MainActor.assumeIsolated { Lab.smooth() }
#if BEASTS && FILM && JOINED
case "orders": MainActor.assumeIsolated { Orders.run() }
#if PRELUDE
case "lead": MainActor.assumeIsolated { Lead.run() }
case "screen": MainActor.assumeIsolated { Nights.screen() }
case "nights": MainActor.assumeIsolated { Nights.run() }
#if CARDS
case "cards": MainActor.assumeIsolated { Cards.run() }
#endif
case "chart": MainActor.assumeIsolated { ChartProbe.run() }
case "host": MainActor.assumeIsolated { HostProbe.run() }
case "brawl": MainActor.assumeIsolated { Brawl.run() }
#endif
#endif
#if FILM && JOINED
case "calls": MainActor.assumeIsolated { Calls.run() }
case "hand": MainActor.assumeIsolated { Reel.hand() }
case "gain": MainActor.assumeIsolated { Reel.gain() }
case "sheets": MainActor.assumeIsolated { Reel.sheets() }
#endif
default: print("qa proof|stuck|fog|veil|film|motion|hands|camera|listen|cycle|night|windows|smooth|steady|restarts|hand|gain|sheets|orders|lead|tale --siege [--seed= --minute= --minutes= --speed= --out=]")
}
if Stand.count.pictures > 0 { print("this run drew \(Stand.count.pictures) pictures") }
