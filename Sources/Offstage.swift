import SceneKit

enum Offstage {
    static func build<T>(_ body: () -> T) -> T {
        guard !Thread.isMainThread else { return body() }
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        let made = body()
        SCNTransaction.commit()
        SCNTransaction.flush()
        return made
    }
}
