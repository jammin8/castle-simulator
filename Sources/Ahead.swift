import Dispatch

final class Ahead {
  private let queue = DispatchQueue(label: "vesper.ahead", qos: .userInteractive)
  private let done = DispatchSemaphore(value: 0)
  private var busy = false

  func start(_ job: @escaping () -> Void) {
    finish()
    busy = true
    queue.async { [done] in
      job()
      done.signal()
    }
  }

  func finish() {
    guard busy else { return }
    done.wait()
    busy = false
  }
}
