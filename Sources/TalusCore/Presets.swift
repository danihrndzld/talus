import Foundation
import simd

/// Original starter library. Everything here was written for Talus.
public enum Presets {
    public struct Group<T>: Identifiable {
        public let name: String; public let items: [T]; public var id: String { name }
    }
    static func c(_ r: Float, _ g: Float, _ b: Float) -> V3 { V3(r, g, b) }
    static func T(
        _ n: String, _ t: NoiseType, _ f: Float, _ oct: Int, _ col: [V3], mode: Int = 0, filter: Int = 0, a: Float = 1,
        b: Float = 0, c: Float = 4, phase: Float = 0, stretch: V3 = V3(1, 1, 1)
    ) -> Texture {
        var k = TexComponent(
            Noise(t, f, octaves: oct, mode: mode), col, filter: filter, a: a, b: b, c: c, phase: phase);
        k.noise.freq *= stretch; return Texture(n, [k])
    }

    public static let textures: [Group<Texture>] = [
        Group(
            name: "Ground",
            items: [
                T(
                    "Dry Earth", .gradient, 6, 6, [c(0.23, 0.15, 0.09), c(0.52, 0.38, 0.24), c(0.8, 0.68, 0.48)],
                    phase: 0.1),
                T("Fine Sand", .smooth, 14, 4, [c(0.72, 0.58, 0.38), c(0.85, 0.72, 0.5), c(0.95, 0.86, 0.68)]),
                T(
                    "Wind Ripples", .sine, 9, 1, [c(0.7, 0.55, 0.36), c(0.84, 0.7, 0.48), c(0.93, 0.83, 0.63)],
                    phase: 0.35, stretch: V3(1, 0.2, 0.1)),
                T(
                    "Cracked Mud", .cellWalls, 5, 1, [c(0.12, 0.08, 0.05), c(0.5, 0.38, 0.27), c(0.62, 0.5, 0.37)],
                    filter: 12, a: 4, b: -0.1),
                T("Meadow", .gradient, 9, 6, [c(0.1, 0.18, 0.05), c(0.24, 0.38, 0.1), c(0.5, 0.56, 0.22)], mode: 1),
            ]),
        Group(
            name: "Rock",
            items: [
                T("Granite", .cells, 12, 3, [c(0.2, 0.19, 0.2), c(0.52, 0.5, 0.49), c(0.82, 0.78, 0.74)], mode: 1),
                T(
                    "Strata", .gradient, 3, 5, [c(0.36, 0.18, 0.12), c(0.7, 0.43, 0.27), c(0.92, 0.76, 0.56)],
                    phase: 0.12, stretch: V3(0.3, 4, 0.3)),
                T(
                    "Slate", .ridged, 4, 6, [c(0.1, 0.12, 0.15), c(0.28, 0.32, 0.36), c(0.5, 0.54, 0.57)],
                    stretch: V3(1, 3, 1)),
                T(
                    "Marble", .gradient, 3, 6, [c(0.95, 0.94, 0.92), c(0.82, 0.81, 0.82), c(0.25, 0.27, 0.33)],
                    filter: 4, a: 4, b: -2, phase: 0.6),
                T(
                    "Basalt", .hexagons, 5, 2, [c(0.05, 0.05, 0.06), c(0.17, 0.17, 0.19), c(0.33, 0.33, 0.35)],
                    phase: 0.04),
            ]),
        Group(
            name: "Water & Sky",
            items: [
                T("Swell", .gradient, 3, 5, [c(0.02, 0.1, 0.16), c(0.06, 0.24, 0.32), c(0.25, 0.5, 0.55)], phase: 0.3),
                T("Ripples", .waves, 5, 3, [c(0.02, 0.1, 0.16), c(0.06, 0.24, 0.32), c(0.25, 0.5, 0.55)]),
                T("Foam", .cellWalls, 7, 3, [c(1, 1, 1), c(0.6, 0.75, 0.78), c(0.1, 0.3, 0.36)], phase: 0.2),
                T(
                    "Billow", .gradient, 3, 6, [c(0, 0, 0), c(0.6, 0.6, 0.62), c(1, 1, 1)], filter: 7, a: 2.6, b: -0.9,
                    phase: 0.4),
            ]),
        Group(
            name: "Pattern",
            items: [
                T("Checker", .checks, 4, 1, [c(0.08, 0.08, 0.09), c(0.5, 0.5, 0.5), c(0.93, 0.92, 0.88)]),
                T(
                    "Bricks", .bricks, 5, 1, [c(0.6, 0.57, 0.52), c(0.55, 0.25, 0.17), c(0.68, 0.3, 0.2)],
                    stretch: V3(1, 2, 1)),
                T("Grid Lines", .grid, 6, 1, [c(0.05, 0.08, 0.12), c(0.1, 0.4, 0.5), c(0.3, 0.95, 1)]),
                T(
                    "Growth Rings", .rings, 4, 1, [c(0.35, 0.19, 0.08), c(0.6, 0.37, 0.18), c(0.8, 0.58, 0.33)],
                    phase: 0.12, stretch: V3(1, 0.1, 1)),
                T("Spots", .dots, 4, 1, [c(0.95, 0.75, 0.2), c(0.6, 0.3, 0.1), c(0.15, 0.08, 0.05)], phase: 0.15),
            ]),
    ]
    static func t(_ n: String) -> Texture { textures.flatMap(\.items).first { $0.name == n }! }
    static func land(
        _ name: String, _ tex: String, _ scale: Float, bump: Float = 0.6, _ f: (inout Material) -> Void = { _ in }
    ) -> Material {
        Material(name) {
            $0.use(0, t(tex), scale: scale, mapping: 1, [.diffuseColor, .ambientColor, .bump]); $0.v.bump = bump;
            $0.v.diffusion = 0.95; $0.v.ambience = 0.35; f(&$0)
        }
    }
    static let snow: Texture = {
        var
            a = TexComponent(
                Noise(.gradient, 7, octaves: 6), [c(0.2, 0.16, 0.13), c(0.42, 0.36, 0.3), c(0.62, 0.56, 0.5)]),
            b = TexComponent(Noise(.gradient, 6, octaves: 4), [c(0.86, 0.9, 0.96), c(0.95, 0.97, 1), c(1, 1, 1)])
        ; a.outAlpha = false; b.bump = 0.15; b.filter = 13; b.a = 1.4; b.b = -0.32; b.c = 0.75;
        b.colors[0] = b.colors[1]; return Texture("Snowline", [a, b], blend1: 11)
    }()
    static let alpine: Texture = {
        let
            g = TexComponent(
                Noise(.gradient, 10, octaves: 6, mode: 1), [c(0.09, 0.16, 0.05), c(0.2, 0.31, 0.1), c(0.4, 0.45, 0.2)]),
            r = TexComponent(
                Noise(.ridged, 6, octaves: 6), [c(0.22, 0.19, 0.17), c(0.42, 0.38, 0.34), c(0.64, 0.6, 0.55)])
        ; return Texture("Alpine", [g, r], blend1: 13)
    }()

    public static let materials: [Group<Material>] = [
        Group(
            name: "Land",
            items: [
                land("Dry Earth", "Dry Earth", 0.8), land("Desert", "Wind Ripples", 1.2, bump: 0.35),
                land("Red Strata", "Strata", 0.6, bump: 0.8), land("Slate Cliffs", "Slate", 0.6, bump: 0.9),
                land("Grassland", "Meadow", 1.2, bump: 0.5), land("Mud Flat", "Cracked Mud", 0.8, bump: 0.7),
                Material("Alpine") {
                    $0.use(0, alpine, scale: 1, mapping: 1, [.diffuseColor, .ambientColor, .bump]); $0.v.bump = 0.7;
                    $0.v.diffusion = 0.95; $0.v.ambience = 0.35
                },
                Material("Snowcap") {
                    $0.use(0, snow, scale: 0.9, mapping: 1, [.diffuseColor, .ambientColor, .bump]); $0.v.bump = 0.6;
                    $0.v.diffusion = 1; $0.v.ambience = 0.4; $0.v.specularity = 0.1
                },
            ]),
        Group(
            name: "Water",
            items: [
                Material("Calm Lake") {
                    $0.use(0, t("Swell"), scale: 1.6, mapping: 1, [.bump]); $0.v.bump = 0.05;
                    $0.v.diffuseColor = c(0.03, 0.12, 0.17); $0.v.ambientColor = c(0.03, 0.12, 0.17);
                    $0.v.diffusion = 0.5; $0.v.specularity = 0.8; $0.v.specularHalo = c(0.1, 0.1, 0.1);
                    $0.v.reflection = 0.75; $0.v.transparency = 0.35; $0.v.transparentColor = c(0.55, 0.8, 0.82);
                    $0.v.refraction = 1.33
                },
                Material("Open Sea") {
                    $0.use(0, t("Ripples"), scale: 0.7, mapping: 1, [.bump]); $0.v.bump = 0.28;
                    $0.v.diffuseColor = c(0.02, 0.09, 0.14); $0.v.ambientColor = c(0.02, 0.1, 0.16);
                    $0.v.specularity = 0.9; $0.v.specularHalo = c(0.12, 0.12, 0.12); $0.v.reflection = 0.55;
                    $0.v.diffusion = 0.7
                },
                Material("Lagoon") {
                    $0.use(0, t("Ripples"), scale: 1.2, mapping: 1, [.bump]); $0.v.bump = 0.09;
                    $0.v.diffuseColor = c(0.04, 0.42, 0.42); $0.v.ambientColor = c(0.05, 0.4, 0.42);
                    $0.v.diffusion = 0.35; $0.v.reflection = 0.35; $0.v.transparency = 0.65;
                    $0.v.transparentColor = c(0.45, 0.95, 0.88); $0.v.refraction = 1.33; $0.v.specularity = 0.6
                },
                Material("Black Mirror") {
                    $0.v.diffuseColor = c(0.01, 0.01, 0.012); $0.v.ambientColor = c(0, 0, 0); $0.v.reflection = 0.85;
                    $0.v.specularity = 1; $0.v.specularHalo = c(0.05, 0.05, 0.05)
                },
            ]),
        Group(
            name: "Stone & Wood",
            items: [
                Material("Granite") {
                    $0.use(0, t("Granite"), scale: 1, [.diffuseColor, .ambientColor, .bump]); $0.v.bump = 0.2;
                    $0.v.specularity = 0.25
                },
                Material("Polished Marble") {
                    $0.use(0, t("Marble"), scale: 0.7, [.diffuseColor, .ambientColor]); $0.v.specularity = 0.8;
                    $0.v.specularHalo = c(0.1, 0.1, 0.1); $0.v.reflection = 0.14
                },
                Material("Basalt") {
                    $0.use(0, t("Basalt"), scale: 1, [.diffuseColor, .ambientColor, .bump]); $0.v.bump = 0.5
                },
                Material("Turned Wood") {
                    $0.use(0, t("Growth Rings"), scale: 1.4, [.diffuseColor, .ambientColor, .bump]); $0.v.bump = 0.05;
                    $0.v.specularity = 0.35; $0.v.reflection = 0.04
                },
                Material("Brick Wall") {
                    $0.use(0, t("Bricks"), scale: 0.8, mapping: 2, [.diffuseColor, .ambientColor, .bump]);
                    $0.v.bump = 0.25
                },
            ]),
        Group(
            name: "Metal",
            items: [
                ("Gold", c(1, 0.72, 0.24)), ("Copper", c(0.93, 0.5, 0.33)), ("Chrome", c(0.9, 0.92, 0.95)),
                ("Gunmetal", c(0.3, 0.33, 0.38)),
            ].map { n, k in
                Material(n) {
                    $0.v.diffuseColor = k; $0.v.ambientColor = k * 0.5; $0.v.diffusion = 0.3; $0.v.ambience = 0.2;
                    $0.v.metallicity = 1; $0.v.reflection = 0.72; $0.v.specularity = 1;
                    $0.v.specularHalo = c(0.15, 0.15, 0.15)
                }
            } + [
                Material("Hammered Bronze") {
                    $0.use(0, t("Granite"), scale: 0.6, [.bump]); $0.v.bump = 0.35;
                    $0.v.diffuseColor = c(0.62, 0.42, 0.2); $0.v.ambientColor = c(0.3, 0.2, 0.1); $0.v.metallicity = 1;
                    $0.v.diffusion = 0.4; $0.v.reflection = 0.45; $0.v.specularity = 0.9
                }
            ]),
        Group(
            name: "Glass & Light",
            items: [
                Material("Clear Glass") {
                    $0.v.diffusion = 0.05; $0.v.ambience = 0; $0.v.transparency = 0.95; $0.v.refraction = 1.5;
                    $0.v.reflection = 0.25; $0.v.specularity = 1; $0.v.specularHalo = c(0.04, 0.04, 0.04)
                },
                Material("Emerald Glass") {
                    $0.v.diffusion = 0.05; $0.v.ambience = 0.1; $0.v.diffuseColor = c(0.05, 0.6, 0.3);
                    $0.v.ambientColor = c(0.05, 0.6, 0.3); $0.v.transparency = 0.88;
                    $0.v.transparentColor = c(0.35, 0.95, 0.6); $0.v.refraction = 1.58; $0.v.reflection = 0.25;
                    $0.v.specularity = 1; $0.v.specularHalo = c(0.04, 0.04, 0.04)
                },
                Material("Neon") {
                    $0.mode = 3; $0.v.diffuseColor = c(0.2, 1, 0.9); $0.v.ambientColor = c(0.2, 1, 0.9);
                    $0.v.diffusion = 0.9; $0.v.ambience = 0.6; $0.v.transparency = 0.2; $0.castShadows = false
                },
                Material("Wire Cage") {
                    $0.use(
                        0,
                        {
                            var g = t("Grid Lines"); g.components[0].filter = 12; g.components[0].a = -4;
                            g.components[0].b = 2.5; return g
                        }(), scale: 1, [.transparency]);
                    $0.mode = 1; $0.v.diffuseColor = c(0.85, 0.55, 0.2); $0.v.ambientColor = c(0.4, 0.25, 0.1);
                    $0.v.specularity = 0.6
                },
            ]),
        Group(
            name: "Volume",
            items: [
                Material("Cumulus Puff") {
                    $0.volume = true; $0.mode = 1; $0.use(0, t("Billow"), scale: 1, [.density]);
                    $0.v.diffuseColor = c(1, 1, 1); $0.v.diffusion = 0.9; $0.v.ambience = 0.9; $0.v.edge = 0.6;
                    $0.v.quality = 0.4; $0.v.fuzzy = 0.8; $0.selfShadows = false
                },
                Material("Ground Mist") {
                    $0.volume = true; $0.use(0, t("Billow"), scale: 0.6, mapping: 1, [.density]);
                    $0.v.diffuseColor = c(0.86, 0.9, 0.94); $0.v.edge = 0.8; $0.v.quality = 0.3; $0.v.fuzzy = 1;
                    $0.castShadows = false; $0.blendAltitude = true
                },
                Material("Light Shaft") {
                    $0.volume = true; $0.mode = 2; $0.v.density = 0.04; $0.v.diffuseColor = c(1, 0.92, 0.7);
                    $0.v.edge = 0.3; $0.additive = true; $0.castShadows = false
                },
                Material("Ember Cloud") {
                    $0.volume = true; $0.use(0, t("Billow"), scale: 1.3, [.density]);
                    $0.v.diffuseColor = c(1, 0.42, 0.1); $0.v.edge = 0.7; $0.v.quality = 0.4; $0.v.fuzzy = 0.6;
                    $0.castShadows = false
                },
            ]),
    ]
    static func m(_ n: String) -> Material { materials.flatMap(\.items).first { $0.name == n }! }

    public static let skies: [Sky] = [
        Sky("Clear Noon") {
            $0.v.altitude = 58; $0.v.cloudCover = 0.25; $0.v.hazeAmount = 0.15
        },
        Sky("Fair Weather"),
        Sky("Golden Hour") {
            $0.v.altitude = 7; $0.v.azimuth = 24; $0.v.sunColor = c(1.25, 0.82, 0.45); $0.v.cloudCover = 0.5;
            $0.v.hazeAmount = 0.5; $0.v.ambient = c(0.55, 0.5, 0.62); $0.v.horizonIllusion = 0.5
        },
        Sky("Ember Dusk") {
            $0.mode = 1; $0.v.altitude = 1.5; $0.v.azimuth = -18; $0.v.sunColor = c(1.3, 0.45, 0.2);
            $0.v.cloudCover = 0.62; $0.v.hazeAmount = 0.6; $0.v.hazeColor = c(0.8, 0.4, 0.3);
            $0.v.ambient = c(0.5, 0.4, 0.55); $0.v.horizonIllusion = 1
        },
        Sky("Moonlit") {
            $0.v.altitude = -26; $0.v.azimuth = 200; $0.v.cloudCover = 0.3; $0.v.stars = 1; $0.v.moonSize = 1.6;
            $0.v.ring = 0.3; $0.v.hazeAmount = 0.12
        },
        Sky("Comet Night") {
            $0.cumulus = false; $0.stratus = false; $0.v.altitude = -40; $0.v.stars = 1; $0.v.comets = 0.9;
            $0.v.moonPhase = 0.12; $0.v.hazeAmount = 0.05
        },
        Sky("After the Rain") {
            $0.v.altitude = 20; $0.v.azimuth = 175; $0.v.rainbow = 0.9; $0.v.cloudCover = 0.55; $0.v.hazeAmount = 0.4;
            $0.mode = 1
        },
        Sky("Overcast") {
            $0.v.cloudCover = 0.92; $0.v.sunColor = c(0.62, 0.64, 0.68); $0.v.shadows = 0.3; $0.v.hazeAmount = 0.6;
            $0.v.skyColor = c(0.4, 0.45, 0.52); $0.v.horizonColor = c(0.66, 0.69, 0.73);
            $0.v.ambient = c(0.75, 0.78, 0.82)
        },
        Sky("Morning Fog") {
            $0.v.altitude = 14; $0.v.fogAmount = 0.35; $0.v.fogHeight = 6; $0.v.fogBlend = 0.35;
            $0.v.fogTurbulence = 0.6; $0.v.sunColor = c(1.1, 0.95, 0.78); $0.v.hazeAmount = 0.5
        },
        Sky("Copper Planet") {
            $0.mode = 2; $0.v.skyColor = c(0.35, 0.12, 0.08); $0.v.horizonColor = c(0.95, 0.55, 0.28);
            $0.v.haloColor = c(1, 0.8, 0.5); $0.v.cloudCover = 0.4; $0.v.cumulusColor = c(1, 0.75, 0.55);
            $0.v.hazeColor = c(0.85, 0.5, 0.3); $0.v.hazeAmount = 0.6; $0.v.ambient = c(0.7, 0.5, 0.42); $0.v.ring = 0.5
        },
        Sky("Sun Shafts") {
            $0.volumetricWorld = true; $0.v.altitude = 24; $0.v.azimuth = 12; $0.v.volumetric = 0.5;
            $0.v.cloudCover = 0.6
        },
        Sky("Studio Grey") {
            $0.mode = 3; $0.v.skyColor = c(0.45, 0.46, 0.48); $0.cumulus = false; $0.stratus = false;
            $0.v.ambient = c(0.8, 0.8, 0.82)
        },
    ]

    /// Ready-made object groups, returned as small scenes.
    public static let objects: [Group<(name: String, make: (Int) -> Scene)>] = [
        Group(
            name: "Landscape",
            items: [
                (
                    "Boulder",
                    { s in
                        one(.mesh, "Boulder", "Granite", V3(14, 10, 14), y: 4) { o, sc in
                            let id = UUID(); sc.meshes[id] = .stone(seed: s); o.mesh = id
                        }
                    }
                ), ("Rock Pile", rockPile),
                (
                    "Snow Peak",
                    { s in
                        one(.terrain, "Snow Peak", "Snowcap", V3(120, 55, 120), y: 27) { o, _ in
                            o.terrain = {
                                var t = Terrain.make(.mountains, seed: s); t.hydraulic(drops: 40000, seed: s);
                                t.normalize(to: 0.95); return t
                            }()
                        }
                    }
                ),
                (
                    "Floating Crystal",
                    { s in
                        one(.terrain, "Floating Crystal", "Emerald Glass", V3(24, 34, 24), y: 24) { o, _ in
                            o.terrain = Terrain.make(.crystals, seed: s); o.terrain!.lattice = true;
                            o.terrain!.smooth = false
                        }
                    }
                ),
            ]),
        Group(
            name: "Carved",
            items: [("Archway", archway), ("Lens", { _ in lens() }), ("Bowl", { _ in bowl() }), ("Dice", dice)]),
    ]
    static func one(
        _ k: Kind, _ n: String, _ mat: String, _ size: V3, y: Float, _ f: (inout Object, inout Scene) -> Void
    ) -> Scene {
        var s = Scene(), o = Object(k, n, Xform(pos: V3(0, y, 0), scale: size)); o.material = m(mat); f(&o, &s);
        s.objects = [o]; return s
    }
    static func rockPile(_ seed: Int) -> Scene {
        var s = Scene(), r = SplitMix(UInt64(seed));
        let ids = (0..<3).map { k in
            let i = UUID(); s.meshes[i] = .stone(seed: seed + k * 17); return i
        };
        for i in 0..<11 {
            let z = Float.random(in: 3...10, using: &r);
            var o = Object(
                .mesh, "Rock \(i + 1)",
                Xform(
                    pos: V3(.random(in: -14...14, using: &r), z * 0.3, .random(in: -14...14, using: &r)),
                    rot: V3(.random(in: 0...40, using: &r), .random(in: 0...360, using: &r), 0),
                    scale: V3(z, z * 0.75, z * 1.1)));
            o.mesh = ids[i % 3]; o.material = m("Granite"); s.objects.append(o)
        }; s.group(Set(s.objects.map(\.id))); s.objects[s.objects.count - 1].name = "Rock Pile"; return s
    }
    static func solid(_ name: String, _ mat: String, _ parts: [(Kind, V3, V3, V3, BooleanOp)]) -> Scene {
        var s = Scene();
        for (i, p) in parts.enumerated() {
            var o = Object(p.0, "\(p.0.rawValue.capitalized) \(i + 1)", Xform(pos: p.1, rot: p.3, scale: p.2));
            o.boolean = p.4; o.material = m(mat); s.objects.append(o)
        }; s.group(Set(s.objects.map(\.id))); s.objects[s.objects.count - 1].name = name; return s
    }
    static func archway(_: Int) -> Scene {
        solid(
            "Archway", "Red Strata",
            [
                (.cube, V3(0, 14, 0), V3(34, 28, 9), .zero, .positive),
                (.cube, V3(0, 7, 0), V3(16, 15, 12), .zero, .negative),
                (.cylinder, V3(0, 14, 0), V3(16, 12, 16), V3(90, 0, 0), .negative),
            ])
    }
    static func lens() -> Scene {
        solid(
            "Lens", "Clear Glass",
            [
                (.sphere, V3(0, 14, -7), V3(26, 26, 26), .zero, .positive),
                (.sphere, V3(0, 14, 7), V3(26, 26, 26), .zero, .intersect),
            ])
    }
    static func bowl() -> Scene {
        solid(
            "Bowl", "Copper",
            [
                (.sphere, V3(0, 11, 0), V3(22, 22, 22), .zero, .positive),
                (.sphere, V3(0, 11, 0), V3(19, 19, 19), .zero, .negative),
                (.cube, V3(0, 23, 0), V3(26, 22, 26), .zero, .negative),
            ])
    }
    static func dice(_: Int) -> Scene {
        let p: [(V3)] = [
            V3(0, 0, -1), V3(1, 0.5, 0.5), V3(1, -0.5, -0.5), V3(0.5, 1, 0.5), V3(-0.5, 1, -0.5), V3(0, 1, 0),
        ]
            ;
        return solid(
            "Dice", "Polished Marble",
            [
                (.cube, V3(0, 9, 0), V3(16, 16, 16), .zero, .positive),
                (.sphere, V3(0, 9, 0), V3(23, 23, 23), .zero, .intersect),
            ] + p.map { (.sphere, V3(0, 9, 0) + $0 * 8, V3(4, 4, 4), .zero, .negative) })
    }
}
