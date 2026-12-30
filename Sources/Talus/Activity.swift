import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
import TalusCore

/// Choices the app remembers between launches.
enum Prefs {
    static let d = UserDefaults.standard
    static func setup() {
        d.register(defaults: [
            "autosave": true, "renderScale": 1.0, "saveFormat": "png", "movieSamples": 4,
            "movieScale": 1.0,
        ])
    }
    static func kept<T>(_ key: String, _ or: T) -> T { d.object(forKey: key) as? T ?? or }
    static var pictures: URL {
        d.string(forKey: "picturesFolder").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("Talus")
    }
    static var mode: RenderMode { RenderMode(rawValue: UInt32(max(0, d.integer(forKey: "renderMode")))) ?? .beauty }
    static var checking: Bool { CommandLine.arguments.contains("--self-check") }
}
/// A remembered number for sliders, which work in Float.
@propertyWrapper struct Kept: DynamicProperty {
    @AppStorage private var v: Double
    init(wrappedValue: Float, _ key: String) { _v = AppStorage(wrappedValue: Double(wrappedValue), key) }
    var wrappedValue: Float {
        get { Float(v) }
        nonmutating set { v = Double(newValue) }
    }
    var projectedValue: Binding<Float> {
        Binding {
            Float(v)
        } set: {
            v = Double($0)
        }
    }
}

/// A short message shown over the picture. `done` fades by itself; the others stay until closed.
struct Note: Identifiable {
    enum Kind { case done, notice, error }
    let id = UUID(); var text: String, kind = Kind.done, detail: String?, action: (name: String, run: () -> Void)?
    init(_ t: String, _ k: Kind = .done, detail: String? = nil, action: (name: String, run: () -> Void)? = nil) {
        text = t; kind = k; self.detail = detail; self.action = action
    }
    /// Says what happened in plain words and keeps the system's own text as a detail.
    init(_ e: Error, retry: (() -> Void)? = nil) {
        let raw = e.localizedDescription, gpu = raw.contains("kIOGPU") || raw.hasSuffix("interrupted")
        self.init(
            gpu
                ? "macOS kept stopping this render to keep the screen smooth. Try again when other video or 3D apps are idle."
                : raw, .error, detail: gpu ? raw : nil, action: retry.map { ("Try Again", $0) })
    }
}

/// Work in progress. Every window shows it, and so does the Dock icon. Use on the main thread.
final class Jobs: ObservableObject {
    struct Job: Identifiable {
        let id = UUID(); let title: String, stop: () -> Void; let start = Date(); let from: Double;
        var fraction: Double, detail = ""
        var left: String? {
            let t = Date().timeIntervalSince(start), f = fraction - from;
            guard t > 2, f > 0.02, fraction < 1 else { return nil }; let s = t / f * (1 - fraction);
            return s < 1
                ? nil
                : s < 90
                    ? "\(Int(s.rounded(.up))) s left"
                    : s < 5400 ? "\(Int((s / 60).rounded(.up))) min left" : String(format: "%.1f h left", s / 3600)
        }
    }
    static let shared = Jobs(); @Published private(set) var list: [Job] = []; private var awake: NSObjectProtocol?
    func begin(_ title: String, from: Double = 0, stop: @escaping () -> Void) -> UUID {
        let j = Job(title: title, stop: stop, from: from, fraction: from); list.append(j)
        if awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Rendering") };
        dock(); return j.id
    }
    func update(_ id: UUID, _ f: Double, _ detail: String) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }; list[i].fraction = f;
        list[i].detail = detail; dock()
    }
    /// Removes the job. If it took long and the user is in another app, macOS shows `news`.
    func end(_ id: UUID, news: String? = nil) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }; let j = list.remove(at: i); dock()
        if list.isEmpty, let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
        guard let news, !NSApp.isActive, !Prefs.checking, Date().timeIntervalSince(j.start) > 10,
            Bundle.main.bundlePath.hasSuffix(".app")
        else { return }
        let c = UNUserNotificationCenter.current();
        c.requestAuthorization(options: [.alert]) { ok, _ in
            guard ok else { return }; let m = UNMutableNotificationContent(); m.title = "Talus"; m.body = news;
            c.add(UNNotificationRequest(identifier: UUID().uuidString, content: m, trigger: nil))
        }
    }
    private func dock() {
        let t = NSApp.dockTile; guard !list.isEmpty else { t.contentView = nil; t.display(); return }
        let v = t.contentView as? DockView ?? DockView(frame: NSRect(origin: .zero, size: t.size));
        v.fraction = list.map(\.fraction).reduce(0, +) / Double(list.count); t.contentView = v; t.display()
    }
    private final class DockView: NSView {
        var fraction = 0.0
        override func draw(_ r: NSRect) {
            NSApp.applicationIconImage.draw(in: bounds);
            let b = CGRect(
                x: bounds.width * 0.14, y: bounds.height * 0.1, width: bounds.width * 0.72, height: bounds.height * 0.08
            )
            NSColor.black.withAlphaComponent(0.6).setFill();
            NSBezierPath(roundedRect: b, xRadius: b.height / 2, yRadius: b.height / 2).fill()
            var f = b.insetBy(dx: 1.5, dy: 1.5); f.size.width = max(f.height, f.width * fraction);
            NSColor.white.setFill(); NSBezierPath(roundedRect: f, xRadius: f.height / 2, yRadius: f.height / 2).fill()
        }
    }
}
final class Flag: @unchecked Sendable { var stop = false }

/// Writes pictures and finds earlier ones.
enum Pictures {
    static let formats = ["png", "tiff", "jpg", "heic", "bmp"]
    static func unique(_ u: URL) -> URL {
        var o = u, n = 2;
        while FileManager.default.fileExists(atPath: o.path) {
            o = u.deletingLastPathComponent().appendingPathComponent(
                "\(u.deletingPathExtension().lastPathComponent) \(n)"
            ).appendingPathExtension(u.pathExtension); n += 1
        }; return o
    }
    static func write(_ i: CGImage, _ u: URL) throws {
        guard let t = UTType(filenameExtension: u.pathExtension), let d = encode(i, as: t) else {
            throw RenderError.failed("the picture could not be written as \(u.pathExtension.uppercased())")
        };
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true);
        try d.write(to: u, options: .atomic)
    }
    static func name(_ title: String, _ d: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX");
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss";
        let t = String(title.map { "/:\\".contains($0) ? "-" : $0 }.prefix(80));
        return "\(t.isEmpty || t.hasPrefix(".") ? "Scene" : t) \(f.string(from: d))"
    }

    // Each automatic picture keeps a copy of its scene in Application Support, so it can be restored.
    static let scenes = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Talus/History")
    static func scene(for u: URL) -> URL {
        scenes.appendingPathComponent(u.deletingPathExtension().lastPathComponent + ".talus")
    }
    static func autosave(_ i: CGImage, _ s: Scene, _ name: String) throws -> URL {
        let u = unique(Prefs.pictures.appendingPathComponent(name + ".png")); try write(i, u);
        let fm = FileManager.default
        // shortcut: scenes above 40 MB are not kept, use compressed files if people miss them
        if let d = try? s.data(), d.count < 40_000_000 {
            try? fm.createDirectory(at: scenes, withIntermediateDirectories: true);
            try? d.write(to: scene(for: u), options: .atomic)
        }
        for old in newest(scenes, "talus").dropFirst(50) { try? fm.removeItem(at: old) }
        return u
    }
    static func newest(_ dir: URL, _ ext: String) -> [URL] {
        let k = URLResourceKey.contentModificationDateKey,
            a =
                (try? FileManager.default.contentsOfDirectory(
                    at: dir, includingPropertiesForKeys: [k], options: .skipsHiddenFiles)) ?? []
        return a.filter { $0.pathExtension.lowercased() == ext }.map {
            ($0, (try? $0.resourceValues(forKeys: [k]).contentModificationDate) ?? .distantPast)
        }.sorted { $0.1 > $1.1 }.map(\.0)
    }
    static func small(_ u: URL, _ size: Int) -> CGImage? {
        CGImageSourceCreateWithURL(u as CFURL, nil).flatMap {
            CGImageSourceCreateThumbnailAtIndex(
                $0, 0,
                [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: size]
                    as CFDictionary)
        }
    }
    static func copy(_ i: CGImage) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([NSImage(cgImage: i, size: .zero)])
    }
    static func reveal(_ u: URL) { NSWorkspace.shared.activateFileViewerSelecting([u]) }

    private final class FormatMenu: NSObject {
        weak var panel: NSSavePanel?;
        @objc func change(_ p: NSPopUpButton) {
            if let t = UTType(filenameExtension: Pictures.formats[max(0, p.indexOfSelectedItem)]) {
                panel?.allowedContentTypes = [t]
            }
        }
    }
    /// Saves into the last folder and format; `ask` or a first save shows the panel.
    @MainActor static func save(_ i: CGImage, _ name: String, ask: Bool, _ m: Model) {
        let fmt = Prefs.d.string(forKey: "saveFormat").flatMap { formats.contains($0) ? $0 : nil } ?? "png"; var u: URL
        if !ask, let f = Prefs.d.string(forKey: "saveFolder"), FileManager.default.fileExists(atPath: f) {
            u = unique(URL(fileURLWithPath: f).appendingPathComponent(name + "." + fmt))
        } else {
            let p = NSSavePanel(), pop = NSPopUpButton(), h = FormatMenu(); h.panel = p;
            pop.addItems(withTitles: formats.map { $0.uppercased() }); pop.selectItem(at: formats.firstIndex(of: fmt)!);
            pop.target = h; pop.action = #selector(FormatMenu.change(_:)); h.change(pop)
            let box = NSStackView(views: [NSTextField(labelWithString: "Format:"), pop]);
            box.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12); p.accessoryView = box;
            p.nameFieldStringValue = name;
            guard withExtendedLifetime(h, { p.runModal() }) == .OK, let q = p.url else { return }
            u = q; Prefs.d.set(q.deletingLastPathComponent().path, forKey: "saveFolder");
            Prefs.d.set(formats[max(0, pop.indexOfSelectedItem)], forKey: "saveFormat")
        }
        do {
            try write(i, u);
            m.note = Note(
                "Saved in \(u.deletingLastPathComponent().lastPathComponent)", action: ("Show", { reveal(u) }))
        } catch { m.note = Note(error) }
    }
}

/// The final picture of one document. It keeps going while the user edits the scene.
final class RenderRun: ObservableObject {
    struct Result: Identifiable {
        let id = UUID(); let image: CGImage, scene: Scene, name: String, passes: Int, total: Int, report: String;
        var file: URL?; var complete: Bool { passes >= total }
    }
    @Published private(set) var image: CGImage?; @Published private(set) var sample = 0;
    @Published private(set) var total = 0; @Published private(set) var running = false; @Published var result: Result?
    /// True while the viewport shows this picture in place of the live one.
    @Published var showing = false
    /// The part of the frame that `image` covers, or nil for all of it.
    private(set) var part: CGRect?
    weak var model: Model?;
    private var job: Renderer.Job?, base: CGImage?, kind = "", scene = Scene(), name = "", flag = Flag();
    private let q = DispatchQueue(label: "app.talus.final", qos: .userInitiated)
    var fraction: Double { total > 0 ? Double(sample) / Double(total) : 0 }
    var canResume: Bool { !running && job != nil && sample > 0 && sample < total }

    /// `area` renders only that part: over the last picture when it has the same size and kind, else as a picture of its own.
    func start(
        _ s: Scene, original: Scene, name n: String, width w: Int, height h: Int, panorama: Bool, mode: RenderMode,
        time: Double, area: CGRect?
    ) {
        flag.stop = true
        do {
            let
                j = try Renderer.shared.get().job(
                    s, view: Viewpoint(s.camera, panorama: panorama), width: w, height: h, mode: mode, time: time),
                k = "\(w) \(h) \(panorama) \(mode)"
            ; base = nil; part = nil
            if let r = area, !panorama {
                let x = max(0, min(w - 1, Int(r.minX * Double(w)))), y = max(0, min(h - 1, Int(r.minY * Double(h))));
                j.region = (
                    x, y, max(1, min(w - x, Int(r.width * Double(w)))), max(1, min(h - y, Int(r.height * Double(h))))
                )
                if k == kind, let i = result?.image, i.width == w, i.height == h {
                    base = i
                } else {
                    part = CGRect(
                        x: Double(x) / Double(w), y: Double(y) / Double(h), width: Double(j.region.w) / Double(w),
                        height: Double(j.region.h) / Double(h))
                }
            }
            kind = part == nil ? k : ""; job = j; scene = original; name = n; image = nil;
            total = max(1, s.render.samples); sample = 0; result = nil; run(j)
        } catch { running = false; model?.note = Note(error) }
    }
    func stop() { flag.stop = true }
    func resume() { if canResume, let j = job { run(j) } }
    private func run(_ j: Renderer.Job) {
        let f = Flag(), n = total, b = base, alone = part != nil; flag = f; running = true; showing = true;
        let id = Jobs.shared.begin("Rendering picture", from: fraction) { f.stop = true }, began = Date()
        q.async {
            var problem: Error?
            do {
                while j.sample < n, !f.stop {
                    try j.step(to: n, cancelled: { f.stop }); if f.stop && j.sample == 0 { break };
                    let i = Self.picture(j, b, alone), k = j.sample;
                    DispatchQueue.main.async {
                        guard self.flag === f else { return }; self.image = i; self.sample = k;
                        Jobs.shared.update(id, Double(k) / Double(n), "\(k) of \(n)")
                    }
                }
            } catch { problem = error }
            DispatchQueue.main.async {
                Jobs.shared.end(id, news: problem == nil && j.sample >= n ? "The picture is ready." : nil);
                if self.flag === f { self.finish(j, problem, Date().timeIntervalSince(began)) }
            }
        }
    }
    private func finish(_ j: Renderer.Job, _ e: Error?, _ time: Double) {
        running = false; if image == nil { showing = false }
        if let i = image {
            let r = Result(
                image: i, scene: scene, name: Pictures.name(name), passes: sample, total: total,
                report:
                    "\(i.width) × \(i.height), \(sample == 1 ? "1 ray" : sample < 16 ? "\(sample) rays" : "up to \(sample) rays") per pixel, \(j.objectCount) objects, \(String(format: "%.1f", j.seconds)) s"
            ); result = r; if r.complete && Prefs.d.bool(forKey: "autosave") { save(r) }
        }
        if let e {
            model?.note = Note(
                e,
                retry: { [weak self] in
                    guard let me = self else { return }; me.canResume ? me.resume() : me.model?.render()
                })
        } else if sample < total {
            model?.note = Note(
                sample == 0 ? "Stopped before the first pass" : "Stopped after pass \(sample) of \(total)", .notice,
                action: canResume ? ("Resume", { [weak self] in self?.resume() }) : nil)
        }
    }
    private func save(_ r: Result) {
        DispatchQueue.global(qos: .userInitiated).async {
            let o = Swift.Result { try Pictures.autosave(r.image, r.scene, r.name) }
            DispatchQueue.main.async {
                switch o {
                case .success(let u):
                    if self.result?.id == r.id { self.result?.file = u }; self.model?.historyChanged += 1;
                case .failure(let e):
                    self.model?.note = Note(
                        "The picture could not be saved in \(Prefs.pictures.lastPathComponent): \(e.localizedDescription)",
                        .error)
                }
            }
        }
    }
    private static func picture(_ j: Renderer.Job, _ b: CGImage?, _ alone: Bool) -> CGImage? {
        guard let i = j.image else { return nil };
        let r = j.region, box = CGRect(x: r.x, y: r.y, width: r.w, height: r.h); if alone { return i.cropping(to: box) }
        guard let b else { return i };
        guard
            let c = CGContext(
                data: nil, width: j.width, height: j.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
            let p = i.cropping(to: box)
        else { return i }
        c.draw(b, in: CGRect(x: 0, y: 0, width: j.width, height: j.height));
        c.draw(p, in: CGRect(x: r.x, y: j.height - r.y - r.h, width: r.w, height: r.h)); return c.makeImage()
    }
}
extension Renderer.Job {
    /// Runs every pass and returns the picture.
    func finish(_ n: Int, cancelled: () -> Bool, progress: (Int) -> Void) throws -> CGImage {
        while sample < max(1, n) {
            if cancelled() { throw CancellationError() }; try step(to: n, cancelled: cancelled); progress(sample)
        }; guard let i = image else { throw RenderError.failed("no picture was produced") }; return i
    }
}
