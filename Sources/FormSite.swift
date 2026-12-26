import SceneKit

extension FormWorld {
    static let shared: FormWorld? = {
        var places = [String]()
        if let inside = Bundle.main.resourcePath { places += [inside + "/Form/world.form", inside + "/Assets/Form/world.form"] }
        places.append(FileManager.default.currentDirectoryPath + "/Assets/Form/world.form")
        guard let path = places.first(where: { FileManager.default.fileExists(atPath: $0) }) else { return nil }
        do {
            let world = try FormWorld(path: path, site: (String(Site.mark, radix: 16), !Site.towers.isEmpty))
            if world.smallestScale > FormChoice.floor { FileHandle.standardError.write(Data("world.form: tiles are too large for their errors, they need a scale of \(Int(world.smallestScale)) and the game goes down to \(Int(FormChoice.floor))\n".utf8)) }
            return world
        } catch {
            FileHandle.standardError.write(Data("world.form: \(error)\n".utf8))
            return nil
        }
    }()
}

func makeWorldForm() -> SCNNode {
    guard let world = FormWorld.shared, let form = WorldForm(world) else { return SCNNode() }
    WorldForm.current = form
    return form.root
}
