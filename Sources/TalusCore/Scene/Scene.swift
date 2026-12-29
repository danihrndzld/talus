import Foundation
import simd

public struct Picture: Codable, Equatable, Identifiable {
    public var id = UUID(), name: String, png: Data
    public init(name: String, png: Data) {
        self.name = name
        self.png = png
    }
}
public struct RenderSettings: Codable, Equatable {
    public var width = 960, height = 540, samples = 16, maxDepth = 6
    public var gamma = true, dither = true, textures = true, shadows = true
    public init() {}
}

public struct Scene: Codable, Equatable {
    public var objects: [Object] = [], meshes: [UUID: Mesh] = [:], pictures: [Picture] = []
    public var camera = Camera(), sky = Sky(), render = RenderSettings(), timeline = Timeline()
    public var savedCameras: [CameraValues?] = [nil, nil, nil, nil]
    public var families = ["None", "Terrain", "Water", "Plants", "Buildings", "Rocks", "Lights", "Vehicles", "Other"]
    public init() {}
    public static func starter() -> Scene {
        var s = Scene(), ground = Object(.plane, "Ground")
        ground.material = Presets.materials[0].items[0]
        ground.xf.scale = V3(1, 1, 1)
        s.objects = [ground]
        return s
    }

    public func index(_ id: UUID?) -> Int? { id.flatMap { i in objects.firstIndex { $0.id == i } } }
    public subscript(id: UUID) -> Object? {
        get { index(id).map { objects[$0] } }
        set { if let i = index(id), let v = newValue { objects[i] = v } }
    }

    // MARK: files
    public static func load(_ d: Data) throws -> Scene { try decoder().decode(Scene.self, from: d) }
    /// A decoder for one file that Talus did not necessarily write.
    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.userInfo[Budget.key] = Budget()
        return d
    }
    public func data() throws -> Data { try JSONEncoder().encode(self) }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        objects = try c.decode([Object].self, forKey: .objects)
        meshes = try c.decode([UUID: Mesh].self, forKey: .meshes)
        pictures = try c.decode([Picture].self, forKey: .pictures)
        camera = try c.decode(Camera.self, forKey: .camera)
        sky = try c.decode(Sky.self, forKey: .sky)
        render = try c.decode(RenderSettings.self, forKey: .render)
        timeline = try c.decode(Timeline.self, forKey: .timeline)
        let views = try c.decode([CameraValues?].self, forKey: .savedCameras)
        savedCameras = (0..<4).map { $0 < views.count ? views[$0] : nil }
        families = try c.decode([String].self, forKey: .families)
        untangle()
        limitSettings()
    }
    private mutating func limitSettings() {
        timeline.duration = max(0.1, min(3600, timeline.duration))
        timeline.fps = max(1, min(240, timeline.fps))
        render.width = max(1, min(16384, render.width))
        render.height = max(1, min(16384, render.height))
        render.samples = max(1, min(65536, render.samples))
        camera.v.limit()
        for i in savedCameras.indices { savedCameras[i]?.limit() }
    }
}
