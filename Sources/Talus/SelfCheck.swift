#if DEBUG
    import SwiftUI
    import TalusCore
    import simd

    /// Debug builds only: `Talus --self-check <folder>` drives the real window with mouse events, opens every lab, saves pictures and prints pass or fail.
    @MainActor enum SelfCheck {
        static weak var model: Model?; static var failures = 0
        static func check(_ ok: Bool, _ what: String) { print(ok ? "pass" : "FAIL", what); if !ok { failures += 1 } }
        /// Undo steps end when a window event ends, so every pause also posts one.
        static func wait(_ s: Double) async {
            if let e = NSEvent.otherEvent(
                with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, subtype: 0, data1: 0, data2: 0)
            {
                NSApp.postEvent(e, atStart: false)
            }; try? await Task.sleep(for: .seconds(s))
        }
        /// While the screen is locked, the window server draws no windows and panels do not slide.
        static var locked: Bool {
            (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
        }
        static func shot(_ w: NSWindow?, _ url: URL) {
            // what the window server shows, which includes glass and other effects that views do not draw themselves
            typealias Take = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            if !locked, let w, let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
                let im = unsafeBitCast(f, to: Take.self)(.null, 8, UInt32(w.windowNumber), 1)?.takeRetainedValue(),
                im.width > 100
            {
                try? NSBitmapImageRep(cgImage: im).representation(using: .png, properties: [:])?.write(to: url); return
            }
            print("note the window server gave no picture for", url.lastPathComponent);
            guard let v = w?.contentView?.superview ?? w?.contentView,
                let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)
            else { print("FAIL no window for", url.lastPathComponent); failures += 1; return };
            v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: url)
        }
        static func find(_ v: NSView?) -> ViewportView? {
            guard let v else { return nil }; if let p = v as? ViewportView { return p };
            for s in v.subviews { if let p = find(s) { return p } }; return nil
        }
        static func event(
            _ v: NSView, _ t: NSEvent.EventType, _ p: CGPoint, _ mods: NSEvent.ModifierFlags = [], _ clicks: Int = 1
        ) {
            guard
                let ev = NSEvent.mouseEvent(
                    with: t, location: v.convert(p, to: nil), modifierFlags: mods,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window!.windowNumber, context: nil,
                    eventNumber: 0, clickCount: clicks, pressure: 1)
            else { return }
            switch t {
            case .leftMouseDown: v.mouseDown(with: ev)
            case .leftMouseUp: v.mouseUp(with: ev)
            case .rightMouseDown: v.rightMouseDown(with: ev)
            case .rightMouseDragged: v.rightMouseDragged(with: ev)
            case .rightMouseUp: v.rightMouseUp(with: ev)
            default: v.mouseDragged(with: ev)
            }
        }
        static func mouse(
            _ v: NSView, _ from: CGPoint, _ to: CGPoint?, _ mods: NSEvent.ModifierFlags = [], clicks: Int = 1,
            right: Bool = false
        ) {
            func e(_ t: NSEvent.EventType, _ p: CGPoint) { event(v, t, p, mods, clicks) }
            e(right ? .rightMouseDown : .leftMouseDown, from);
            if let t = to {
                for i in 1...8 {
                    let k = CGFloat(i) / 8;
                    e(
                        right ? .rightMouseDragged : .leftMouseDragged,
                        CGPoint(x: from.x + (t.x - from.x) * k, y: from.y + (t.y - from.y) * k))
                }
            }; e(right ? .rightMouseUp : .leftMouseUp, to ?? from)
        }
        /// Pushes an object that rested on the ground at a height of `rest` against it, with its Y handle.
        static func magnet(_ m: Model, _ v: ViewportView, _ id: UUID, _ rest: Float, _ shot: () -> Void) async {
            func height() -> Float { m.shown[id]!.xf.pos.y - rest }
            func pull(_ y: CGFloat, _ mods: NSEvent.ModifierFlags = []) -> Float {
                guard let e = v.handles()?.1[1] else { return .nan }
                mouse(v, e, CGPoint(x: e.x, y: e.y + y), mods); return height()
            }
            if let e = v.handles()?.1[1] {
                let low = CGPoint(x: e.x, y: e.y + 120)
                event(v, .leftMouseDown, e); event(v, .leftMouseDragged, low)
                await wait(0.6); shot(); event(v, .leftMouseUp, low)
            }
            check(abs(height()) < 0.01, "the ground stops what is pushed down (\(height()))")
            let up = pull(-15), free = pull(40, .option)
            check(abs(up) < 0.01, "a short pull does not free it (\(up))")
            check(free < -1, "Option takes it through the ground (\(free))")
            var line = TimeMagnet(); let near = line.time(at: 103, 200, 10, [5], on: true)
            check(near == 5 && line.holds, "the timeline holds at a key (\(near))")
            m.magnet = false; let off = pull(15); m.magnet = true
            check(off < free - 0.1, "without the magnet nothing holds it (\(off))"); m.toGround()
        }
        static func key(_ v: NSView, _ c: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags = []) {
            if let e = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: v.window!.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c,
                isARepeat: false, keyCode: code)
            {
                v.keyDown(with: e)
            }
        }
        static func until(_ s: Double, _ ok: () -> Bool) async -> Bool {
            let end = Date().addingTimeInterval(s); while !ok() { if Date() > end { return false }; await wait(0.05) };
            return true
        }
        /// A turn of the wheel, or a slide of two fingers when `fine`.
        static func scroll(_ v: NSView, _ p: CGPoint, _ x: Int32, _ y: Int32, fine: Bool) {
            guard
                let c = CGEvent(
                    scrollWheelEvent2Source: nil, units: fine ? .pixel : .line, wheelCount: 2, wheel1: y, wheel2: x,
                    wheel3: 0)
            else { check(false, "a scroll event exists"); return }
            // an event without a window counts from the bottom left of the main screen
            let w = v.convert(p, to: nil);
            c.location = CGPoint(x: w.x, y: CGDisplayBounds(CGMainDisplayID()).height - w.y);
            if let e = NSEvent(cgEvent: c) { v.scrollWheel(with: e) }
        }
        static func apart(_ a: CGPoint?, _ b: CGPoint?) -> CGFloat {
            guard let a, let b else { return .infinity }; return hypot(a.x - b.x, a.y - b.y)
        }
        /// Orbit, zoom, pan, history, the lock and the camera, with real events.
        static func navigating(_ m: Model, _ w: NSWindow, _ v: ViewportView, _ dir: URL, _ ball: UUID) async {
            m.viewKind = .camera; m.display = .both; m.selection = [ball]; m.cameraFollows = false;
            Prefs.d.removeObject(forKey: "hintsLeft"); m.moves = 0; m.hints = true; await wait(0.5);
            let cam = m.scene.camera.v, keys = m.scene.timeline, top = m.shown[ball]!,
                spot = top.xf.pos + V3(0, 0, -top.xf.scale.z / 2)
            ;
            func at() -> CGPoint? { v.project(spot) }
            // the surface under the pointer is near the front of the sphere
            guard let p = at() else { check(false, "the sphere is in the picture"); return };
            mouse(v, p, CGPoint(x: p.x + 80, y: p.y + 30), right: true);
            check(m.viewKind == .director && m.eye != cam, "a right drag orbits in the perspective view");
            check(apart(at(), p) < 12, "the place under the pointer stays (\(apart(at(), p)) points away)");
            check(m.scene.camera.v == cam && m.scene.timeline == keys, "orbiting leaves the camera and its keys alone");
            await wait(0.1); shot(w, dir.appendingPathComponent("20-orbit.png"));
            check(await until(2) { !m.moving }, "the view comes to rest"); let one = m.eye;
            let q = at()!; scroll(v, q, 0, 3, fine: false);
            check(
                length(m.eye.pos - spot) < length(one.pos - spot) - 1 && apart(at(), q) < 12,
                "the wheel moves closer to what is under the pointer (\(apart(at(), q)) points away)");
            await wait(0.4); let two = m.eye; scroll(v, at()!, 30, 0, fine: true);
            check(abs(m.eye.yaw - two.yaw - 12) < 0.1, "two fingers orbit (\(m.eye.yaw - two.yaw)°)");
            Prefs.d.set(true, forKey: "fingersPan"); let yaw = m.eye.yaw, pos = m.eye.pos;
            scroll(v, at()!, 30, 0, fine: true); Prefs.d.removeObject(forKey: "fingersPan");
            check(m.eye.yaw == yaw && m.eye.pos != pos, "two fingers pan when the setting says so"); await wait(0.4);
            check(!m.hints, "the hints leave after three moves");
            m.zoom(0.2); await wait(0.4); let three = m.eye; m.selection = [ball]; m.frame();
            check(await until(2) { !m.moving } && m.eye != three, "F frames the sphere"); let framed = m.eye;
            m.back(); check(await until(2) { m.eye == three }, "⌘[ goes back"); await wait(0.3); m.forward();
            check(await until(2) { m.eye == framed }, "⌘] goes forward"); await wait(0.3);
            for _ in 0..<400 { m.orbit(0, -2) };
            check(m.eye.pos.y >= 0.5 && m.eye.pos.y < 3, "orbiting stays above the ground (\(m.eye.pos.y))");
            await wait(0.3); let here = m.eye; m.cameraFollows = true; m.see(.camera);
            check(m.viewKind == .camera && m.scene.camera.v == cam, "⌘1 shows the camera and does not move it");
            m.orbit(20, 0); check(m.scene.camera.v != cam && m.viewKind == .camera, "the open lock moves the camera");
            await wait(0.3); m.undo?.undo(); check(m.scene.camera.v == cam, "undo returns the camera");
            m.cameraFollows = false; m.see(.director);
            check(await until(2) { !m.moving } && m.eye == here, "⌘2 returns to the same perspective");
            m.cameraFollows = true; m.back();
            check(m.scene.camera.v == cam, "going back to the camera view leaves it there");
            m.cameraFollows = false; m.see(.director); _ = await until(2) { !m.moving };
            m.placeCamera(); check(m.scene.camera.v == here && m.viewKind == .camera, "⌥⌘0 puts the camera here");
            await wait(0.3); m.undo?.undo(); check(m.scene.camera.v == cam, "undo returns the camera again");
            m.see(.top); await wait(0.4); let s = m.orthoScale, r = CGPoint(x: v.area.midX + 90, y: v.area.midY + 40);
            let spot2 = m.shown[ball]!.xf.pos, far = apart(v.project(spot2), r); scroll(v, r, 0, 2, fine: false);
            check(
                m.orthoScale < s && abs(apart(v.project(spot2), r) / far - CGFloat(s / m.orthoScale)) < 0.02,
                "a flat view also zooms at the pointer");
            let c = m.orthoCentre; mouse(v, r, CGPoint(x: r.x + 40, y: r.y), right: true);
            check(m.viewKind == .top && m.orthoCentre != c, "a right drag slides a flat view");
            check(
                AxisBall.hit(CGPoint(x: AxisBall.side / 2, y: AxisBall.side / 2), m.view(1)) == .top,
                "the ball shows the top in the top view");
            await handling(m, w, v, dir, ball); m.see(.top);
            m.leaveFlat(); check(m.viewKind == .director && m.view(1).forward.y < -0.99, "the ball leaves a flat view");
            m.viewKind = .camera; await wait(0.3)
        }
        /// The pointer over things, clicks through them, and walking.
        static func handling(_ m: Model, _ w: NSWindow, _ v: ViewportView, _ dir: URL, _ ball: UUID) async {
            m.see(.camera); m.selection = []; m.tool = .move; await wait(0.4);
            let c = m.shown[ball]!.xf.pos, p = v.project(c)!; v.look(p);
            check(await until(2) { v.lit == ball }, "the object under the pointer lights up");
            shot(w, dir.appendingPathComponent("22-hover.png"));
            v.look(CGPoint(x: v.area.minX + 5, y: v.area.minY + 5));
            check(await until(2) { v.lit == nil }, "the sky does not");
            let cam = m.eye.pos, n = m.scene.objects.count; m.create(.cube); let back = m.selection.first!;
            m.move(c + normalize(c - cam) * 40 - m.shown[back]!.xf.pos); m.selection = []; mouse(v, p, nil);
            check(m.selection == [ball], "a click selects the nearest"); mouse(v, p, nil);
            check(m.selection == [back], "a second click selects what is behind"); mouse(v, p, nil);
            check(m.selection != [back] && !m.selection.isEmpty, "the next click goes on");
            m.selection = [back]; m.delete(); check(m.scene.objects.count == n, "the extra cube is gone");
            await wait(0.3);
            let from = m.eye;
            for _ in 0..<30 { m.walk(V3(0, 0, 1), 1.0 / 60, fast: false) }
            check(
                length(m.eye.pos - from.pos) > 1 && m.viewKind == .director && m.scene.camera.v == from,
                "walking moves the view and not the camera (\(length(m.eye.pos - from.pos)))");
            for _ in 0..<600 { m.walk(V3(0, -1, 0), 1.0 / 60, fast: true) }
            let land = m.land(under: m.eye.pos + V3(0, 20, 0), m.shown) ?? -1;
            check(
                abs(m.eye.pos.y - land - CameraValues.eyes) < 0.2,
                "the eyes stay above the land (\(m.eye.pos.y - land))");
            await wait(0.3)
        }
        /// How far two pictures of the same part are from each other, from 0 to 1.
        static func unlike(_ a: CGImage?, _ b: CGImage?) -> Double {
            func small(_ i: CGImage?) -> [UInt8]? {
                guard let i else { return nil }
                var p = [UInt8](repeating: 0, count: 64 * 36 * 4)
                let c = CGContext(
                    data: &p, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 256,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
                c?.interpolationQuality = .high; c?.draw(i, in: CGRect(x: 0, y: 0, width: 64, height: 36)); return p
            }
            guard let a = small(a), let b = small(b) else { return 1 }
            return zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) / 255
        }
        /// Render draws what is in the window, also when the camera stands somewhere else.
        static func renderingTheView(_ m: Model, _ w: NSWindow, _ v: ViewportView, _ dir: URL) async {
            for (k, name) in [(ViewKind.director, "perspective"), (.front, "front")] {
                m.viewKind = k; if k == .director { m.orbit(150, 0); m.zoom(0.4) }
                await wait(0.3); m.run.result = nil; _ = await until(5) { !m.moving }; await wait(1.5)
                let f = v.frameArea, seen = v.picture.contents.map { $0 as! CGImage },
                    z = CGFloat(seen?.width ?? 0) / v.bounds.width
                let part = seen?.cropping(
                    to: CGRect(x: f.minX * z, y: f.minY * z, width: f.width * z, height: f.height * z))
                shot(w, dir.appendingPathComponent("14-\(name).png")); let cam = m.scene.camera; m.render()
                check(await until(20) { m.run.result != nil }, "the \(name) view renders")
                let d = unlike(part, m.run.result?.image)
                check(d < 0.03, "the picture is what the \(name) view showed (\(d))")
                check(m.scene.camera == cam && m.viewKind == k, "and the camera and the view stay where they are")
                await wait(0.4); shot(w, dir.appendingPathComponent("15-\(name)-result.png"))
            }
            m.viewKind = .camera
        }
        /// Rendering in the window, its card, files, history, areas, stopping, movies, keys and the context menu.
        static func rendering(_ m: Model, _ w: NSWindow, _ v: ViewportView, _ dir: URL, _ ball: UUID) async {
            let home = dir.appendingPathComponent("home"), d = Prefs.d;
            for k in ["autosave", "renderScale", "renderMode", "panorama", "saveFolder", "saveFormat"] {
                d.removeObject(forKey: k)
            }; d.set(home.path, forKey: "picturesFolder"); m.viewKind = .camera; m.display = .both; m.note = nil;
            m.region = nil; m.selection = [ball];
            m.edit("r") {
                $0.render.width = 640; $0.render.height = 360; $0.render.samples = 16
            }; await wait(0.5)
            m.render();
            check(
                await until(5) { m.run.image != nil && m.run.showing && !v.final.isHidden },
                "⌘R shows the render in the view");
            check(!Jobs.shared.list.isEmpty, "the status list shows the work");
            check(await until(20) { m.run.result?.file != nil }, "the finished picture saves itself")
            guard let r = m.run.result, let f = r.file else { return };
            check(
                f.path.hasPrefix(home.path) && Pictures.small(f, 100) != nil
                    && FileManager.default.fileExists(atPath: Pictures.scene(for: f).path),
                "the picture and its scene are on disk (\(f.lastPathComponent))");
            check(Jobs.shared.list.isEmpty, "the status list clears"); await wait(0.5);
            shot(w, dir.appendingPathComponent("10-result.png"));
            check(
                ResultCard.provider(r).registeredTypeIdentifiers.contains("public.png"),
                "the card can be dragged out as a PNG")
            let was = (try? Scene.load(m.scene.data())) ?? Scene(); m.move(V3(5, 0, 0));
            check(!m.run.showing, "an edit brings back the live view"); await wait(0.5);
            check(v.final.isHidden, "the final picture steps aside");
            do {
                m.replace(try Scene.load(Data(contentsOf: Pictures.scene(for: f))), "Restore Scene");
                check(m.scene == was, "history restores the scene")
            } catch { check(false, "restore: \(error)") }; await wait(0.2); m.undo?.undo();
            check(m.scene != was, "undo reverses the restore"); await wait(0.2)
            d.set(dir.path, forKey: "saveFolder"); d.set("jpg", forKey: "saveFormat");
            Pictures.save(r.image, "one-click", ask: false, m); Pictures.save(r.image, "one-click", ask: false, m);
            check(
                ["one-click.jpg", "one-click 2.jpg"].allSatisfy {
                    FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path)
                }, "Save uses the last folder and format and never overwrites")
            await renderingTheView(m, w, v, dir); m.render()
            check(await until(20) { m.run.result != nil }, "the camera view renders again")
            // area over the earlier picture, then on its own
            let a = v.area, p = CGPoint(x: a.minX + a.width * 0.25, y: a.minY + a.height * 0.25),
                q = CGPoint(x: a.midX, y: a.midY)
            ; key(v, "c", 8); check(m.drawingRegion, "C starts an area"); mouse(v, p, q);
            check(
                m.region.map { abs($0.width - 0.25) < 0.01 && abs($0.minX - 0.25) < 0.01 } ?? false && !m.drawingRegion,
                "dragging draws the area");
            await wait(0.4); shot(w, dir.appendingPathComponent("11-area.png"))
            m.render(); check(await until(20) { m.run.result != nil }, "the area renders");
            check(
                m.run.result?.image.width == 640 || m.run.result?.image.width == 160,
                "the area gives a full or a cropped picture (\(m.run.result?.image.width ?? 0))");
            m.run.result = nil; m.render();
            check(
                await until(20) { m.run.result?.image.width == 160 && m.run.result?.image.height == 90 },
                "without an earlier picture only the area is made");
            await wait(0.4); shot(w, dir.appendingPathComponent("12-area-result.png")); key(v, "\u{1b}", 53);
            key(v, "\u{1b}", 53);
            check(
                m.region == nil && m.selection == [ball], "Esc closes the picture, then the area, before the selection")
            // stopping and resuming
            m.edit("r") {
                $0.render.samples = 256; $0.render.width = 1280; $0.render.height = 720
            }; m.render(); check(await until(8) { m.run.sample > 1 }, "a long render runs"); m.stopWork();
            check(await until(3) { !m.run.running }, "it stops");
            check(
                m.run.canResume && m.run.result?.complete == false && m.run.result?.file == nil
                    && m.note?.action?.name == "Resume", "it can resume and is not saved as finished");
            await wait(0.4); shot(w, dir.appendingPathComponent("13-stopped.png")); let k = m.run.sample;
            m.run.resume(); check(await until(8) { m.run.sample > k }, "Resume continues"); m.render();
            check(
                await until(8) { m.run.sample > 0 } && Jobs.shared.list.count == 1,
                "⌘R again starts over with one job (\(Jobs.shared.list.count))");
            m.run.stop(); _ = await until(3) { !m.run.running }
            d.set(true, forKey: "panorama");
            m.edit("r") {
                $0.render.samples = 1; $0.render.width = 640; $0.render.height = 360
            }; m.render();
            check(await until(9) { m.run.result?.image.height == 320 }, "a panorama is twice as wide as high");
            d.set(false, forKey: "panorama")
            // movies in the background
            let film = dir.appendingPathComponent("film.mov");
            MovieSheet.start(m, film, format: 0, samples: 1, scale: 0.25, range: 0...0.2);
            check(
                await until(20) { Jobs.shared.list.isEmpty } && FileManager.default.fileExists(atPath: film.path),
                "a movie renders in the background");
            let size = try? Data(contentsOf: film).count
            MovieSheet.start(m, film, format: 0, samples: 4, scale: 1, range: 0...6);
            check(
                await until(10) { Jobs.shared.list.first?.detail.hasPrefix("frame 3") ?? false },
                "the movie reports frames");
            m.stopWork();
            check(
                await until(8) { Jobs.shared.list.isEmpty }
                    && FileManager.default.fileExists(atPath: dir.appendingPathComponent("film (partial).mov").path)
                    && (try? Data(contentsOf: film).count) == size,
                "stopping keeps finished frames apart from the earlier movie")
            let doc = dir.appendingPathComponent("batch.talus"), out = dir.appendingPathComponent("batch");
            try? m.scene.data().write(to: doc); try? Data("x".utf8).write(to: dir.appendingPathComponent("bad.talus"));
            Batch.start([doc, dir.appendingPathComponent("bad.talus")], out, m);
            check(
                await until(15) { Jobs.shared.list.isEmpty }
                    && FileManager.default.fileExists(atPath: out.appendingPathComponent("batch.png").path)
                    && m.note?.kind == .error, "a batch saves good files and names bad ones");
            await wait(0.4); shot(w, dir.appendingPathComponent("14-batch.png"))
            // keys, menu, panels, messages
            key(v, "e", 14); check(m.tool == .rotate, "E rotates"); key(v, "r", 15);
            check(m.tool == .scale, "R scales"); key(v, "w", 13); check(m.tool == .move, "W moves");
            let cam = m.scene.camera.v; key(v, "@", 19, [.option, .shift]); m.navigate { $0.yaw += 30 };
            key(v, "2", 19, .option);
            check(
                await until(2) { m.eye == cam } && m.scene.savedCameras[1] == cam,
                "⌥⇧2 saves a view and ⌥2 returns to it");
            m.viewKind = .camera; await wait(0.3);
            m.selection = [];
            if let c = v.project(m.shown[ball]!.xf.pos) {
                let t = v.menu(at: c).items.map(\.title);
                check(
                    t.contains("Drop to Land") && m.selection == [ball], "the context menu selects and offers actions")
            }
            key(v, "g", 5); key(v, "?", 44, .shift);
            check(
                await until(3) {
                    m.guides && NSApp.windows.contains { $0.title == "Keyboard Shortcuts" && $0.isVisible }
                },
                "G shows the grid and ? opens the window with the keys");
            m.note = Note(
                RenderError.failed(
                    "Impacting Interactivity (0000000e:kIOGPUCommandBufferCallbackErrorImpactingInteractivity)"),
                retry: {});
            check(!m.note!.text.contains("kIOGPU") && m.note!.detail!.contains("kIOGPU"), "errors use plain words");
            await wait(0.5); shot(w, dir.appendingPathComponent("15-keys.png")); m.guides = false
            if let k = NSApp.windows.first(where: { $0.title == "Keyboard Shortcuts" }) {
                shot(k, dir.appendingPathComponent("17-shortcuts.png")); k.close()
            }
            m.note = Note("Saved"); check(await until(5) { m.note == nil }, "a success message fades");
            m.inspector = false; m.sidebar = false;
            let filled = await until(5) { v.window != nil && v.bounds.width > w.contentView!.bounds.width - 20 }
            if locked {
                print("note the screen is locked, so nobody checked that the panels hide")
            } else {
                check(filled, "the panels hide and the view fills the window")
            }
            await wait(0.5);
            shot(w, dir.appendingPathComponent("16-no-panels.png")); m.inspector = true; m.sidebar = true;
            await wait(1);
            check(find(w.contentView) === v, "the view survives hiding the panels");
            d.removeObject(forKey: "picturesFolder"); d.set(false, forKey: "autosave")
        }
        /// An editor changes the scene itself, and the commands of the menu bar keep working while it has the keys.
        static func editing(_ m: Model, _ land: UUID) async {
            m.selection = [land]; m.open(.terrain); await wait(0.5);
            guard let e = m.editors[.terrain] else { check(false, "the editor exists"); return }
            let h0 = m.shown[land]!.terrain!.h
            // SwiftUI gestures need the focus, which the check never takes, so the stroke goes to the model
            m.holding = true
            for x in [Float(0.4), 0.6] {
                m.edit("Raise Land", live: true) {
                    $0[land]?.terrain?.paint(
                        at: SIMD2(x, 0.5), radius: 0.1, softness: 0.5, flow: 0.5, level: 0.5, mode: .raise)
                }; await wait(1)
            }
            m.holding = false; check(m.shown[land]!.terrain!.h != h0, "a brush stroke changes the land");
            check(e.undoManager === m.undo, "the editor shares the undo of the scene"); m.undo?.undo();
            check(m.shown[land]?.terrain?.h == h0, "one undo takes back a stroke that rested for a second");
            if let menu = NSApp.mainMenu?.items.first(where: { $0.title == "Scene" })?.submenu {
                menu.delegate?.menuNeedsUpdate?(menu); menu.update()
                check(
                    menu.items.first { $0.title == "Render" }?.isEnabled == true,
                    "the menu bar works while an editor is open")
            } else {
                check(false, "the Scene menu exists")
            }; await wait(0.2)
        }
        /// Pictures for the README: opens the example scenes in `from` and saves the window.
        static func shots(_ m: Model, _ w: NSWindow, _ from: URL, _ dir: URL) async {
            NSApp.appearance = NSAppearance(named: .darkAqua); w.setContentSize(NSSize(width: 1440, height: 860));
            let d = Prefs.d; d.set(dir.appendingPathComponent("renders").path, forKey: "picturesFolder");
            d.set(true, forKey: "autosave")
            func open(_ n: String) async {
                m.replace(
                    (try? Scene.load(Data(contentsOf: from.appendingPathComponent(n + ".talus")))) ?? Scene(), "Open");
                m.edit("s") {
                    $0.render.width = 960; $0.render.height = 540; $0.render.samples = 16
                }; m.display = .render; await wait(0.5)
            }
            for n in ["Checker Dream", "Emerald Pyramid", "Glass Lagoon", "Neon Valley", "Chrome Tide"] {
                await open(n); m.render(); _ = await until(60) { m.run.result?.file != nil }
            }
            m.tab = .sky; m.store(0); m.note = nil; await wait(1.5);
            shot(w, dir.appendingPathComponent("render.png")); m.showHistory = true; await wait(2.5);
            if let p = NSApp.windows.first(where: { $0.className.contains("Popover") }) {
                shot(p, dir.appendingPathComponent("history.png"))
            } else {
                print("no popover")
            }; m.showHistory = false
            await open("Checker Dream"); m.tab = .material; m.display = .both;
            m.selection = Set(m.scene.objects.filter { $0.name == "Gold Ring" }.map(\.id)); m.run.result = nil;
            m.note = nil; await wait(6); shot(w, dir.appendingPathComponent("edit.png")); m.open(.material);
            await wait(5); shot(m.editors[.material], dir.appendingPathComponent("materials.png")); m.closeEditors();
            await wait(0.8)
            await open("Emerald Pyramid"); m.selection = Set(m.scene.objects.filter { $0.name == "Mesas" }.map(\.id));
            m.open(.terrain); await wait(5); shot(m.editors[.terrain], dir.appendingPathComponent("terrain.png"))
            d.removeObject(forKey: "picturesFolder")
        }
        static func run(_ dir: URL) async {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); await wait(2);
            let docs = NSApp.windows.filter { $0.isVisible && $0.frame.width > 700 };
            check(docs.count == 1, "one document window opens (\(docs.map(\.title)))")
            guard let m = model, let w = docs.first, let v = find(w.contentView) else {
                check(false, "window and viewport exist"); exit(1)
            }; w.setContentSize(NSSize(width: 1380, height: 860))
            if let from = ProcessInfo.processInfo.environment["TALUS_SHOTS"] {
                await shots(m, w, URL(fileURLWithPath: from), dir); exit(0)
            }
            m.createTerrain(.mountains); let land = m.selection.first!; m.move(V3(0, 0, 60)); m.create(.sphere);
            let ball = m.selection.first!;
            m.move(V3(-30, 0, 0) - (m.shown[ball]!.xf.pos * V3(1, 0, 1)) + V3(0, 0, -20));
            m.setMaterial(Presets.materials.flatMap(\.items).first { $0.name == "Clear Glass" }!); m.create(.cube);
            let cube = m.selection.first!; m.move(-(m.shown[cube]!.xf.pos * V3(1, 0, 1)) + V3(20, 0, -20));
            m.createLight(.spot); m.create(.path); m.selection = [cube]
            await wait(2); shot(w, dir.appendingPathComponent("01-create.png"))
            // picking and dragging through real events
            m.selection = []; let c = v.project(m.shown[ball]!.xf.pos)!; mouse(v, c, nil);
            check(m.selection == [ball], "a click selects the sphere"); let p0 = m.shown[ball]!.xf.pos; await wait(0.2);
            mouse(v, c, CGPoint(x: c.x + 60, y: c.y)); let p1 = m.shown[ball]!.xf.pos;
            check(p1.x > p0.x + 1 && abs(p1.y - p0.y) < 0.01, "a drag moves it along the ground (\(p0.x) to \(p1.x))")
            await wait(0.2); m.undo?.undo();
            check(length((m.shown[ball]?.xf.pos ?? V3()) - p0) < 0.01, "one undo reverses the whole drag");
            m.undo?.redo(); check(length(m.shown[ball]!.xf.pos - p1) < 0.01, "redo repeats it")
            if let (_, e) = v.handles() {
                mouse(v, e[1], CGPoint(x: e[1].x, y: e[1].y - 40));
                check(m.shown[ball]!.xf.pos.y > p1.y + 1, "the Y handle lifts it")
                await wait(0.2); await magnet(m, v, ball, p1.y) { shot(w, dir.appendingPathComponent("23-magnet.png")) }
            } else {
                check(false, "handles exist")
            }
            await wait(0.2); m.toGround(); let r = m.shown[ball]!;
            check(abs(r.xf.pos.y - r.xf.scale.y / 2) < 0.05, "Drop to Ground rests it on the ground"); await wait(0.2);
            let far = m.shown[land]!.xf.pos;
            m.transform("t") { _, q in
                var q = q; q[3].x = far.x; q[3].z = far.z; return q
            }; m.toLand();
            check(
                m.shown[ball]!.xf.pos.y > r.xf.pos.y + 1,
                "Drop to Land rests it on the terrain (\(m.shown[ball]!.xf.pos.y))");
            await wait(0.2); m.undo?.undo(); await wait(0.2)
            m.tool = .rotate;
            let hoop = v.ring(1), front = hoop.max { $0.at.y < $1.at.y }!.at.x,
                grip = hoop.min { abs($0.at.x - front - 30) < abs($1.at.x - front - 30) }!, x0 = m.shown[ball]!.xf,
                place = Handle.onRing(.zero, axis: 1, radius: 10, angle: Float(grip.step) / 48 * 2 * .pi)
            ;
            shot(w, dir.appendingPathComponent("21-rings.png"));
            mouse(v, grip.at, CGPoint(x: grip.at.x + 40, y: grip.at.y));
            // the grabbed place of the object itself, before and after
            let x1 = m.shown[ball]!.xf, moved = x1.quat.act(x0.quat.inverse.act(place)),
                went = v.project(x1.pos + moved)!.x - v.project(x0.pos + place)!.x
            ;
            check(
                went > 10, "a drag to the right on a ring carries the front of the object to the right (\(went) points)"
            );
            m.tool = .scale; let s0 = m.shown[ball]!.xf.scale;
            if let (_, e) = v.handles() {
                mouse(v, e[0], CGPoint(x: e[0].x + 40, y: e[0].y), .shift); let s1 = m.shown[ball]!.xf.scale;
                check(s1.x > s0.x * 1.1 && abs(s1.x / s0.x - s1.y / s0.y) < 0.02, "Shift scales evenly")
            }; m.tool = .move
            let empty = CGPoint(x: v.area.minX + 4, y: v.area.minY + 4);
            mouse(v, empty, CGPoint(x: v.area.maxX - 4, y: v.area.maxY - 4));
            check(m.selection.contains(cube) && m.selection.contains(ball), "a rectangle selects several objects");
            let n0 = m.scene.objects.count; m.selection = [ball, cube]; m.group();
            check(m.scene.objects.count == n0 + 1, "Group adds a group"); m.ungroup();
            check(m.scene.objects.count == n0 && m.selection == [ball, cube], "Ungroup restores the parts")
            await wait(0.2); m.duplicate(Xform(pos: V3(0, 25, 0), scale: V3(1, 1, 1)), times: 3);
            check(m.scene.objects.count == n0 + 6, "Replicate makes three copies of two objects"); await wait(0.2);
            m.undo?.undo(); check(m.scene.objects.count == n0, "undo removes the copies"); await wait(0.2);
            m.selection = [cube]; m.copy(); m.paste();
            check(m.scene.objects.count == n0 + 1, "Copy and Paste adds one object"); m.delete();
            check(m.scene.objects.count == n0, "Delete removes it")
            // animation
            m.selection = [cube]; let a0 = m.shown[cube]!.xf.pos; m.addKey([.transform]); m.setTime(3);
            m.move(V3(0, 40, 0));
            check(m.scene.timeline.tracks.first?.keys.times.count == 2, "moving a keyed object adds a key");
            m.setTime(1.5); let mid = m.shown[cube]!.xf.pos.y - a0.y;
            check(abs(mid - 20) < 3, "it is half way at half time (\(mid))"); m.setTime(0);
            check(length(m.shown[cube]!.xf.pos - a0) < 0.01, "it is back at the start");
            m.edit("c") { $0.camera.v.yaw += 5 };
            check(m.scene.timeline.tracks.count == 1, "an unkeyed camera stays unkeyed")
            // save and load
            let u = dir.appendingPathComponent("check.talus");
            do {
                try m.snapshot(contentType: .talus).data().write(to: u); let q = try Scene.load(Data(contentsOf: u));
                check(
                    q.objects.count == m.scene.objects.count && q.timeline == m.scene.timeline,
                    "the document survives saving and loading")
            } catch { check(false, "save: \(error)") }
            m.viewKind = .top; m.display = .both; await wait(1.5);
            shot(w, dir.appendingPathComponent("02-top.png")); m.viewKind = .camera;
            m.edit("s") { $0.sky = Presets.skies.first { $0.name == "Golden Hour" }! };
            m.tab = .sky; await wait(1.5);
            shot(w, dir.appendingPathComponent("03-sky.png")); m.tab = .material;
            m.display = .render; await wait(3); shot(w, dir.appendingPathComponent("04-material.png"));
            m.tab = .scene; m.viewKind = .director; m.display = .wire; await wait(1);
            shot(w, dir.appendingPathComponent("05-director-wire.png"));
            m.tab = .object; m.viewKind = .camera; m.display = .both
            m.createStone(); let stone = m.selection.first!
            for (e, s) in [
                (Editor.terrain, land), (.material, land), (.mesh, stone), (.motion, cube), (.pictures, ball),
            ] {
                m.selection = [s]; m.open(e); await wait(e == .material ? 3 : 1.8);
                check(m.editors[e]?.isVisible == true, "\(e.rawValue) opens");
                shot(m.editors[e], dir.appendingPathComponent("editor-\(e).png"))
            }
            await editing(m, land); m.closeEditors(); check(m.editors.isEmpty, "the editors close")
            let lab = NSWindow(
                contentViewController: NSHostingController(
                    rootView: TextureLab(model: m, texture: .constant(Presets.textures[0].items[1]))));
            lab.orderBack(nil); await wait(1.5); shot(lab, dir.appendingPathComponent("sheet-texture.png")); lab.close()
            m.selection = [ball]
            for l in Sheet.allCases {
                m.sheet = l; await wait(1.8); check(w.attachedSheet != nil, "\(l.rawValue) opens");
                shot(w.attachedSheet, dir.appendingPathComponent("sheet-\(l.rawValue).png")); m.sheet = nil;
                await wait(0.7)
            }
            await navigating(m, w, v, dir, ball); await rendering(m, w, v, dir, ball)
            do {
                var t = m.shown; t.objects[t.index(ball)!].url = "https://example.com/?a=1&b=\"2\"";
                let j = try Renderer.shared.get().job(t, width: 320, height: 180, mode: .objectID); try j.step();
                let h = Files.html(t, j);
                check(
                    h.contains("title=\"Sphere 1\"") && h.contains("a=1&amp;b=&quot;2&quot;"),
                    "the image map links the sphere");
                try h.write(to: dir.appendingPathComponent("map.html"), atomically: true, encoding: .utf8)
            } catch { check(false, "image map: \(error)") }
            check(
                [
                    "javascript:x", " JavaScript:x", "java\nscript:x", "\u{1}javascript:x", "data:text/html,x",
                    "vbscript:x", "file:///x", "javascript:\u{0E33}=1", "javascript:\u{301}x",
                ].allSatisfy { Files.link($0).isEmpty }, "the image map drops unsafe links");
            check(
                ["https://a.b/c?d=e:f", "HTTP://a.b", "mailto:a@b.c", "page.html", "/x:y", "#top"].allSatisfy {
                    Files.link($0) == $0
                }, "the image map keeps web, mail and relative links");
            check(
                Files.esc("\"\u{301}<\u{301}>&'") == "&quot;\u{301}&lt;\u{301}&gt;&amp;&#39;",
                "the image map escapes names")
            check(m.note?.kind != .error, "no error was shown \(m.note?.text ?? "")");
            if let root = ProcessInfo.processInfo.environment["TALUS_LEGACY"],
                let e = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil)
            {
                let all = e.compactMap { $0 as? URL };
                func first(_ x: String) -> [URL] { Array(all.filter { $0.pathExtension.lowercased() == x }.prefix(1)) }
                m.edit("Clear") { $0.objects = [] };
                let had = (Libraries.objects.items.count, Libraries.materials.items.count);
                Files.importFiles(first("br4") + first("obp") + first("mat"), m); await wait(2);
                check(m.scene.objects.count > 1, "a Bryce scene imports (\(m.scene.objects.count) objects)");
                check(
                    Libraries.objects.items.count > had.0,
                    "a Bryce object library imports (\(Libraries.objects.items.count))");
                check(
                    Libraries.materials.items.count > had.1,
                    "a Bryce material library imports (\(Libraries.materials.items.count))");
                check(m.note?.kind == .notice, "the import explains its limits"); m.note = nil; m.frame();
                await wait(2); shot(w, dir.appendingPathComponent("06-import.png"))
            }
            print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
        }
    }
#endif
