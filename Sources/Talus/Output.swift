import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import TalusCore
import simd

@MainActor enum Files {
    static let pictures = ["png", "jpg", "jpeg", "tiff", "tif", "bmp", "gif", "heic", "psd"]
    static let legacy = ["br4", "obp", "mat", "br3", "brc"]
    static func picture(_ u: URL) -> Picture? {
        guard let d = try? Data(contentsOf: u), let i = decodeImage(d) else { return nil };
        return picture(i, u.deletingPathExtension().lastPathComponent)
    }
    /// Pictures are kept at 2048 pixels or less, twice what the renderer samples.
    static func picture(_ i: CGImage, _ name: String) -> Picture? {
        let k = min(1, 2048 / CGFloat(max(i.width, i.height)));
        guard
            let c = CGContext(
                data: nil, width: max(1, Int(CGFloat(i.width) * k)), height: max(1, Int(CGFloat(i.height) * k)),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }; c.interpolationQuality = .high;
        c.draw(i, in: CGRect(x: 0, y: 0, width: c.width, height: c.height));
        return c.makeImage().flatMap { encode($0, as: .png) }.map { Picture(name: name, png: $0) }
    }
    static func importDialog(_ m: Model) {
        importFiles(Panels.open(["talus"] + legacy + Formats.meshIn + Formats.heightIn, many: true), m)
    }
    static func importFiles(_ us: [URL], _ m: Model) {
        var notes: [String] = []
        for u in us {
            let e = u.pathExtension.lowercased(), name = u.deletingPathExtension().lastPathComponent
            do {
                if e == "talus" {
                    let s = try Scene.load(Data(contentsOf: u)); m.edit("Merge \(name)") { $0.merge(s) }
                } else if legacy.contains(e) {
                    let l = try LegacyImport(Data(contentsOf: u));
                    notes += l.notes.map { "\(u.lastPathComponent): \($0)" }
                    if e == "mat" || l.scene.objects.isEmpty {
                        Libraries.materials.add(l.materials.map { ($0.name, $0) }, group: name);
                        notes.append("\(l.materials.count) materials were added to your library.")
                    } else if e == "obp" {
                        let tops = l.scene.objects.filter { $0.parent == nil };
                        Libraries.objects.add(
                            tops.map { o in
                                var s = Scene(); let ids = l.scene.descendants(o.id);
                                s.objects = l.scene.objects.filter { ids.contains($0.id) };
                                let k = Set(s.objects.compactMap(\.mesh));
                                s.meshes = l.scene.meshes.filter { k.contains($0.key) }; return (o.name, s)
                            }, group: name);
                        notes.append("\(tops.count) objects were added to your object library.")
                    } else {
                        let starter = m.scene.objects.count <= 1;
                        m.edit("Import \(name)") { s in
                            if starter {
                                s.objects = []; s.camera = l.scene.camera; s.sky.v.azimuth = l.scene.sky.v.azimuth;
                                s.sky.v.altitude = l.scene.sky.v.altitude
                            }; s.merge(l.scene)
                        }
                    }
                } else if Formats.meshIn.contains(e) {
                    var me = try Formats.readMesh(u);
                    let fit = me.normalizeToUnitBox(), big = max(fit.scale.x, fit.scale.y, fit.scale.z, 1e-6);
                    if me.normals.count != me.positions.count { me.computeNormals() }; let id = UUID(); var s = Scene();
                    s.meshes[id] = me; var o = Object(.mesh, name); o.mesh = id; o.xf.scale = fit.scale * (30 / big);
                    o.xf.pos.y = o.xf.scale.y / 2; s.objects = [o]; m.insert(s, name)
                } else if e == "pgm" || e == "dem" {
                    let t = try Formats.readHeights(u); var o = Object(.terrain, name, Xform(scale: V3(120, 36, 120)));
                    o.terrain = t; m.add(o)
                } else if let p = picture(u) {
                    m.createPicture(p)
                } else {
                    throw FormatError.unsupported(e)
                }
            } catch { notes.append("\(u.lastPathComponent): \(error.localizedDescription)") }
        }
        if !notes.isEmpty {
            m.note = Note(
                Array(NSOrderedSet(array: notes)).compactMap { $0 as? String }.prefix(12).joined(separator: "\n"),
                .notice)
        }
    }
    static func importTerrain(_ m: Model) {
        for u in Panels.open(Formats.heightIn, many: true) {
            do {
                var o = Object(.terrain, u.deletingPathExtension().lastPathComponent, Xform(scale: V3(120, 36, 120)));
                o.terrain = try Formats.readHeights(
                    u, size: u.pathExtension.lowercased() == "pgm" || u.pathExtension.lowercased() == "dem" ? nil : 512);
                m.add(o)
            } catch { m.note = Note(error) }
        }
    }
    static func importPresets(_ m: Model) {
        for u in Panels.open(["json"] + legacy, many: true) {
            if u.pathExtension.lowercased() != "json" { importFiles([u], m); continue };
            let g = u.deletingPathExtension().lastPathComponent;
            do {
                let d = try Data(contentsOf: u); if (try? Libraries.materials.load(d, group: g)) != nil { continue };
                if (try? Libraries.skies.load(d, group: g)) != nil { continue };
                if (try? Libraries.textures.load(d, group: g)) != nil { continue };
                try Libraries.objects.load(d, group: g)
            } catch { m.note = Note("\(u.lastPathComponent) is not a Talus preset file.", .error) }
        }
    }
    static func exportMesh(_ mesh: Mesh, _ fail: (String) -> Void) {
        let p = NSSavePanel(), pop = NSPopUpButton(); pop.addItems(withTitles: Formats.meshOut.map { $0.uppercased() });
        let box = NSStackView(views: [NSTextField(labelWithString: "Format:"), pop]);
        box.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12); p.accessoryView = box;
        p.nameFieldStringValue = "Object"; guard p.runModal() == .OK, let u = p.url else { return };
        let e = Formats.meshOut[max(0, pop.indexOfSelectedItem)],
            out = u.pathExtension.lowercased() == e ? u : u.appendingPathExtension(e)
        ; do { try Formats.writeMesh(mesh, out) } catch { fail(error.localizedDescription) }
    }
    static func exportSelection(_ m: Model, adaptive: Float) {
        let
            ids =
                m.selection.isEmpty
                ? Set(m.shown.objects.filter { $0.kind != .plane && $0.kind != .slab }.map(\.id)) : m.selection,
            mesh = Formats.mesh(of: ids, in: m.shown, adaptive: adaptive)
        ;
        guard !mesh.triangles.isEmpty else {
            m.note = Note("Nothing in the selection has a surface to export.", .notice); return
        };
        if m.picked.contains(where: { $0.boolean != .neutral }) {
            m.note = Note("Boolean parts are exported as separate whole shapes.", .notice)
        }; exportMesh(mesh) { m.note = Note($0, .error) }
    }
    /// A picture plus an HTML page whose image map links each named object.
    static func imageMap(_ m: Model) {
        guard let dir = Panels.folder("Export Here") else { return };
        let s = m.shown, w = s.render.width, h = s.render.height
        let f = Flag(), n = max(1, s.render.samples), id = Jobs.shared.begin("Exporting image map") { f.stop = true }
        Task.detached {
            var note: Note?;
            do {
                let r = try Renderer.shared.get(),
                    im = try r.job(s, width: w, height: h).finish(n, cancelled: { f.stop }) { k in
                        DispatchQueue.main.async { Jobs.shared.update(id, Double(k) / Double(n), "\(k) of \(n)") }
                    }, j = try r.job(s, width: w, height: h, mode: .objectID)
                ; try j.step(); try Pictures.write(im, dir.appendingPathComponent("scene.png"));
                try Self.html(s, j).write(
                    to: dir.appendingPathComponent("scene.html"), atomically: true, encoding: .utf8);
                note = Note(
                    "scene.html and scene.png saved in \(dir.lastPathComponent)",
                    action: ("Show", { Pictures.reveal(dir.appendingPathComponent("scene.html")) }))
            } catch is CancellationError { note = Note("Stopped. Nothing was exported.") } catch { note = Note(error) }
            let q = note;
            await MainActor.run {
                Jobs.shared.end(id, news: q?.kind == .done ? q?.text : nil); m.note = q
            }
        }
    }
    /// Web, mail and relative links only: scenes can come from other people, and browsers ignore spaces and control characters inside a scheme.
    // Both work on code points: as a Character, ":" or a quote followed by a combining mark no longer equals itself.
    nonisolated static func link(_ u: String) -> String {
        let c = u.unicodeScalars.filter { $0.value > 0x20 && $0.value != 0x7f },
            head = c.prefix { !"/?#".unicodeScalars.contains($0) }
        ; guard let i = head.firstIndex(of: ":") else { return String(c) };
        return ["http", "https", "mailto"].contains(String(head[..<i]).lowercased()) ? String(c) : ""
    }
    nonisolated static func esc(_ t: String) -> String {
        let m: [UnicodeScalar: String] = ["&": "&amp;", "\"": "&quot;", "'": "&#39;", "<": "&lt;", ">": "&gt;"];
        return t.unicodeScalars.map { m[$0] ?? String($0) }.joined()
    }
    nonisolated static func html(_ s: Scene, _ j: Renderer.Job) -> String {
        var rows: [Int: [(Int, Int, Int)]] = [:], step = max(1, j.height / 90); if step > j.height { step = 1 }
        for y in stride(from: 0, to: j.height, by: step) {
            var seen: [Int: (Int, Int)] = [:];
            for x in 0..<j.width {
                let id = Int(j.pixel(x, y).x) - 1;
                if id >= 0 { let q = seen[id] ?? (x, x); seen[id] = (min(q.0, x), max(q.1, x)) }
            }; for (k, v) in seen { rows[k, default: []].append((y, v.0, v.1)) }
        }
        let areas = rows.sorted { $0.key < $1.key }.compactMap { k, r -> String? in
            guard j.ids.indices.contains(k), let o = s[j.ids[k]], o.kind != .plane || !o.url.isEmpty else {
                return nil
            }; let pts = r.map { "\($0.1),\($0.0)" } + r.reversed().map { "\($0.2 + 1),\($0.0)" };
            let safe = link(o.url);
            return
                "<area shape=\"poly\" coords=\"\(pts.joined(separator: ","))\" href=\"\(safe.isEmpty ? "#" : esc(safe))\" alt=\"\(esc(o.name))\" title=\"\(esc(o.name))\">"
        }
        return
            "<!DOCTYPE html>\n<html lang=\"en\"><head><meta charset=\"utf-8\"><title>Scene</title></head><body>\n<img src=\"scene.png\" width=\"\(j.width)\" height=\"\(j.height)\" usemap=\"#scene\" alt=\"Rendered scene\">\n<map name=\"scene\">\n\(areas.joined(separator: "\n"))\n</map></body></html>\n"
    }
}

enum Movie {
    static func frames(_ s: Scene) -> Int { max(1, Int((s.timeline.duration * Double(s.timeline.fps)).rounded())) }
    /// Writes an H.264 or ProRes movie, or numbered PNG files when `url` is a folder. Stopping keeps the finished frames, as "name (partial)" for a movie, so an earlier movie is never replaced by half of a new one.
    @discardableResult static func write(
        _ s: Scene, to url: URL, width: Int, height: Int, samples: Int, prores: Bool = false,
        range: ClosedRange<Double>? = nil, sequence: Bool = false, cancelled: () -> Bool = { false },
        progress: (Int, Int, CGImage) -> Void = { _, _, _ in }
    ) throws -> (url: URL, frames: Int) {
        let r = try Renderer.shared.get(), fps = max(1, s.timeline.fps), a = range?.lowerBound ?? 0,
            n = range.map { max(1, Int((($0.upperBound - $0.lowerBound) * Double(fps)).rounded())) } ?? frames(s)
        func frame(_ i: Int) throws -> CGImage {
            let t = a + Double(i) / Double(fps);
            return try r.image(s.at(t), width: width, height: height, samples: samples, time: t, cancelled: cancelled)
        }
        if sequence {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true);
            for i in 0..<n {
                do {
                    let im = try frame(i);
                    try Pictures.write(im, url.appendingPathComponent(String(format: "frame%05d.png", i)));
                    progress(i + 1, n, im)
                } catch is CancellationError where i > 0 { return (url, i) }
            }; return (url, n)
        }; var made = n
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mov");
        defer { try? FileManager.default.removeItem(at: tmp) }
        let w = try AVAssetWriter(outputURL: tmp, fileType: .mov),
            input = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: [
                    AVVideoCodecKey: prores ? AVVideoCodecType.proRes422 : .h264, AVVideoWidthKey: width,
                    AVVideoHeightKey: height,
                ])
        ; input.expectsMediaDataInRealTime = false
        let ad = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            ]);
        w.add(input);
        guard w.startWriting() else { throw w.error ?? RenderError.failed("the movie could not be started") };
        w.startSession(atSourceTime: .zero)
        for i in 0..<n {
            do {
                try autoreleasepool {
                    let im = try frame(i);
                    while !input.isReadyForMoreMediaData {
                        if w.status == .failed { throw w.error ?? RenderError.failed("the movie stopped") };
                        Thread.sleep(forTimeInterval: 0.005)
                    }
                    var pb: CVPixelBuffer?;
                    guard let pool = ad.pixelBufferPool,
                        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let b = pb
                    else { throw RenderError.failed("not enough memory for the movie") };
                    CVPixelBufferLockBaseAddress(b, []);
                    let c = CGContext(
                        data: CVPixelBufferGetBaseAddress(b), width: width, height: height, bitsPerComponent: 8,
                        bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue);
                    c?.draw(im, in: CGRect(x: 0, y: 0, width: width, height: height));
                    CVPixelBufferUnlockBaseAddress(b, []);
                    guard ad.append(b, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
                    else { throw w.error ?? RenderError.failed("a frame could not be written") }; progress(i + 1, n, im)
                }
            } catch is CancellationError where i > 0 { made = i; break } catch { w.cancelWriting(); throw error }
        }
        input.markAsFinished(); let g = DispatchSemaphore(value: 0); w.finishWriting { g.signal() }; g.wait();
        guard w.status == .completed else { throw w.error ?? RenderError.failed("the movie could not be finished") }
        if made < n {
            let p = Pictures.unique(
                url.deletingLastPathComponent().appendingPathComponent(
                    url.deletingPathExtension().lastPathComponent + " (partial)"
                ).appendingPathExtension(url.pathExtension));
            try FileManager.default.moveItem(at: tmp, to: p); return (p, made)
        }
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: url)
        }
        return (url, n)
    }
}
struct MovieSheet: View {
    @ObservedObject var model: Model; @AppStorage("movieFormat") private var format = 0;
    @AppStorage("movieSamples") private var samples = 4; @AppStorage("movieScale") private var scale = 1.0;
    @State private var from = 0.0; @State private var to = 0.0
    var body: some View {
        SheetFrame(
            title: "Render Animation", confirm: "Render…", ready: to > from,
            cancel: { model.sheet = nil }, done: go
        ) {
            Fields(.sheet) {
                Picker("Format", selection: $format) {
                    Text("H.264 Movie").tag(0); Text("ProRes Movie").tag(1); Text("PNG Image Sequence").tag(2)
                };
                Picker("Size", selection: $scale) {
                    ForEach([0.25, 0.5, 1, 2], id: \.self) {
                        Text(
                            verbatim:
                                "\(Self.even(model.scene.render.width, $0)) × \(Self.even(model.scene.render.height, $0))"
                        ).tag($0)
                    }
                };
                Picker("Smoothing", selection: $samples) {
                    ForEach([1, 4, 16, 36, 64], id: \.self) { Text($0 == 1 ? "Off" : "\($0) rays per pixel").tag($0) }
                }
                LabeledContent("Range") {
                    HStack(spacing: Space.s) {
                        TextField("From", value: $from, format: .number).frame(width: Size.number);
                        Text("to"); TextField("To", value: $to, format: .number).frame(width: Size.number);
                        Text("seconds")
                    }.labelsHidden()
                }
                LabeledContent("Frames per second", value: "\(model.scene.timeline.fps)")
                Text(
                    "The animation shows what the camera sees. You can keep working while it renders. If you stop it, the finished frames are kept."
                )
                .font(.small).foregroundStyle(.secondary)
            }.scrollDisabled(true)
        }.onAppear { to = model.scene.timeline.duration }
    }
    static func even(_ x: Int, _ s: Double) -> Int { max(2, Int(Double(x) * s) / 2 * 2) }
    func go() {
        guard to > from, let u = format == 2 ? Panels.folder("Save Frames Here") : Panels.save("Animation", "mov")
        else { return }; model.sheet = nil;
        Self.start(model, u, format: format, samples: samples, scale: scale, range: max(0, from)...to)
    }
    /// Renders in the background; the status list shows progress and can stop it.
    static func start(_ m: Model, _ u: URL, format k: Int, samples n: Int, scale: Double, range: ClosedRange<Double>) {
        let s = m.scene, w = even(s.render.width, scale), h = even(s.render.height, scale), f = Flag(),
            id = Jobs.shared.begin("Rendering animation") { f.stop = true }
        Task.detached {
            var note: Note, news: String?
            do {
                let o = try Movie.write(
                    s, to: u, width: w, height: h, samples: n, prores: k == 1, range: range, sequence: k == 2,
                    cancelled: { f.stop }
                ) { i, t, _ in
                    DispatchQueue.main.async { Jobs.shared.update(id, Double(i) / Double(t), "frame \(i) of \(t)") }
                }; let full = !f.stop; if full { news = "The animation is ready." };
                note = Note(
                    full
                        ? "Animation saved"
                        : "Stopped. \(o.frames) finished \(o.frames == 1 ? "frame was" : "frames were") kept.",
                    full ? .done : .notice, action: ("Show", { Pictures.reveal(o.url) }))
            } catch is CancellationError { note = Note("Stopped before the first frame") } catch { note = Note(error) }
            let a = note, b = news;
            await MainActor.run {
                Jobs.shared.end(id, news: b); m.note = a
            }
        }
    }
}

enum CommandLineRender {
    static let help =
        "Talus --render scene.talus picture.png [more pairs] [--size 1920x1080] [--samples 64] [--time 2.5] [--panorama]\nA .mov output renders the whole animation. Bryce .br4 files are accepted as input.\n"
    static func run(_ args: [String]) -> Int32 {
        var files: [String] = [], size: (Int, Int)?, samples: Int?, time = 0.0, pano = false, i = 0
        while i < args.count {
            let a = args[i], next = i + 1 < args.count ? args[i + 1] : "";
            switch a {
            case "--size":
                let p = next.split(separator: "x").compactMap { Int($0) };
                guard p.count == 2 else { return fail("--size needs a value such as 1920x1080") }; size = (p[0], p[1]);
                i += 1;
            case "--samples":
                guard let n = Int(next), n > 0 else { return fail("--samples needs a number") }; samples = n; i += 1;
            case "--time": guard let t = Double(next) else { return fail("--time needs seconds") }; time = t; i += 1;
            case "--panorama": pano = true;
            default: if a.hasPrefix("--") { return fail("unknown option \(a)") }; files.append(a)
            }; i += 1
        }
        guard !files.isEmpty, files.count % 2 == 0 else {
            return fail("give an input and an output for each picture\n" + help)
        }; var bad: Int32 = 0
        for k in stride(from: 0, to: files.count, by: 2) {
            do {
                let u = URL(fileURLWithPath: files[k]), o = URL(fileURLWithPath: files[k + 1]),
                    d = try Data(contentsOf: u),
                    s = u.pathExtension.lowercased() == "talus" ? try Scene.load(d) : try LegacyImport(d).scene,
                    w = size?.0 ?? s.render.width, h = size?.1 ?? s.render.height, n = samples ?? s.render.samples,
                    t0 = Date()
                if o.pathExtension.lowercased() == "mov" {
                    try Movie.write(s, to: o, width: w / 2 * 2, height: h / 2 * 2, samples: n)
                } else {
                    guard let t = UTType(filenameExtension: o.pathExtension),
                        let q = encode(
                            try Renderer.shared.get().image(
                                s.at(time), view: Viewpoint(s.at(time).camera, panorama: pano), width: w, height: h,
                                samples: n, time: time), as: t)
                    else { throw RenderError.failed("unknown picture type \(o.pathExtension)") }; try q.write(to: o)
                }; print("\(o.lastPathComponent)  \(w)x\(h)  \(String(format: "%.2f", Date().timeIntervalSince(t0))) s")
            } catch {
                FileHandle.standardError.write(Data("\(files[k]): \(error.localizedDescription)\n".utf8)); bad = 1
            }
        }
        return bad
    }
    static func fail(_ m: String) -> Int32 { FileHandle.standardError.write(Data((m + "\n").utf8)); return 2 }
}
