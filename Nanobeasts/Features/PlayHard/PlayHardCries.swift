import Foundation

/// Short, procedural creature calls. Each family has a mouth gesture,
/// vocal texture and size. Evolution changes its timing, weight and register.
enum PlayHardCries {
    private struct Voice {
        let names: [String]
        let gesture: Gesture
        let texture: Texture
        let register, size, duration: Double

        init(_ names: [String], _ gesture: Gesture, _ texture: Texture,
             _ registerHz: Double, _ size: Double, _ milliseconds: Double) {
            self.names = names
            self.gesture = gesture
            self.texture = texture
            self.register = registerHz
            self.size = size
            duration = milliseconds / 1000
        }
    }

    // CreatureStage.name, from hatchling to final form. Size sets the length
    // of the vocal tract, independently of fold vibration and lung capacity.
    private static let families: [Voice] = [
        .init(["Tutoria"], .peep, .soft, 724, 0.69, 422),
        .init(["Ampaw", "Ampunch", "Ampact"], .yap, .spark, 402, 0.86, 338),
        .init(["Aquablossom", "Hydralilly"], .coo, .water, 553, 0.97, 524),
        .init(["Aquamity", "Dragquanimity", "Seraphydra"], .squeal, .water, 871, 0.74, 465),
        .init(["Circute", "Synaptor", "Cognetix"], .question, .servo, 392, 0.77, 371),
        .init(["Drakling", "Noctalisk", "Cosmeraus"], .yowl, .scale, 359, 0.94, 531),
        .init(["Draklysm", "Triklopsar"], .roar, .spirit, 161, 1.4, 665),
        .init(["Emberspout", "Geyserpent"], .sputter, .steam, 647, 0.85, 445),
        .init(["Flarva", "Igneatoad", "Lavacrook"], .croak, .scale, 320, 1.07, 399),
        .init(["Glitchlet", "Devicore", "Overnode"], .giggle, .glitch, 587, 0.77, 438),
        .init(["Kittanium", "Leonite", "Steelking"], .meow, .alloy, 489, 0.87, 497),
        .init(["Komantis", "Dracmanteon"], .chitter, .spark, 774, 0.76, 352),
        .init(["Larvagon", "Chrysalis", "Sylvernalis"], .whimper, .shell, 698, 0.71, 381),
        .init(["Lavacoon", "Armalisk", "Gladiatorb"], .sputter, .shell, 312, 0.96, 408),
        .init(["Leafalon", "Ferrohawk", "Stratalclaw"], .screech, .feather, 930, 0.62, 391),
        .init(["Lithicub"], .yap, .stone, 262, 1.14, 443),
        .init(["Netspark", "Solvolt", "Spectsurge"], .peep, .glitch, 504, 0.59, 332),
        .init(["Pebblatops", "Ceraforge", "Terraton"], .bellow, .stone, 141, 1.45, 645),
        .init(["Petralithe", "Litheglade"], .question, .soft, 617, 0.75, 401),
        .init(["Rumbleep", "Landrill"], .snort, .servo, 246, 1.19, 386),
        .init(["Slimerick", "Bogsterrant", "Murkhemoth"], .giggle, .water, 326, 1.2, 492),
        .init(["Sludgling", "Toxispike"], .hiss, .water, 468, 0.87, 439),
        .init(["Sparklutter", "Ampterra", "Cryoshock"], .squeal, .spark, 958, 0.63, 325),
        .init(["Sproutomb", "Bloomwraith", "Necroflora"], .whimper, .spirit, 473, 1.1, 552),
        .init(["Stinglet", "Reapion"], .chitter, .shell, 530, 0.65, 403),
        .init(["Therabolt"], .roar, .spark, 191, 1.27, 558),
        .init(["Umbralare", "Nocturnyx"], .yowl, .stone, 227, 1.18, 610),
        .init(["Vexile", "Clawgust"], .screech, .scale, 339, 0.96, 427),
        .init(["Whimpergeist", "Purrltergeist"], .meow, .spirit, 572, 0.85, 660),
        .init(["Wybit", "Wyborg"], .yap, .servo, 468, 0.73, 384),
        .init(["Zenithruption"], .roar, .scale, 115, 1.53, 854),
        .init(["Dozolin", "Narcolin"], .snore, .soft, 205, 1.13, 683),
        .init(["Collipup", "Collibloom", "Collosom"], .yap, .soft, 538, 0.8, 464),
        .init(["Rubbull", "Bullder"], .snort, .stone, 172, 1.31, 502),
        .init(["Spirillo", "Runursa"], .coo, .spirit, 314, 1.2, 603),
        .init(["Anvilet", "Anvilon"], .bellow, .alloy, 188, 1.33, 548),
        .init(["Brewbit", "Scaldron", "Chugernaut"], .squeal, .steam, 767, 0.81, 515),
        .init(["Wartox", "Smogroak", "Miasmorg"], .croak, .water, 201, 1.23, 480),
        .init(["Reveri", "Dremir"], .squeal, .spirit, 594, 1.01, 616),
        .init(["Camolet", "Camoflair"], .chitter, .feather, 688, 0.7, 430),
        .init(["Nimsect", "Sablade"], .hiss, .shell, 642, 0.63, 375),
        .init(["Neuril", "Neuragon"], .coo, .servo, 659, 0.92, 587),
        .init(["Jinxter", "Prankenstein"], .giggle, .scale, 556, 0.84, 540)
    ]

    /// Fraction of call, relative fold speed, jaw opening, breath pressure.
    /// Zero pressure separates the two yaps or the beats of a chitter.
    private typealias Pose = (time: Double, pitch: Double, jaw: Double, pressure: Double)
    private enum Gesture {
        case peep, yap, coo, squeal, question, yowl, roar, sputter, croak, giggle
        case meow, chitter, whimper, screech, bellow, snort, hiss, snore

        var poses: [Pose] {
            switch self {
            case .peep:
                [(0, 0.64, 0.1, 0), (0.08, 1.13, 0.7, 1), (0.31, 0.87, 0.3, 0),
                 (0.43, 0.69, 0.1, 0), (0.54, 1, 0.4, 0.8), (0.75, 1.4, 0.7, 1),
                 (1, 1.11, 0.2, 0)]
            case .yap:
                [(0, 0.5, 0.2, 0), (0.05, 1.26, 1, 1), (0.3, 0.59, 0.1, 0),
                 (0.42, 0.48, 0.3, 0), (0.51, 1.36, 1, 1), (0.73, 0.79, 0.65, 0.74),
                 (1, 0.46, 0, 0)]
            case .coo:
                [(0, 0.58, 0, 0), (0.24, 0.96, 0.2, 0.9), (0.43, 0.79, 0.52, 0.63),
                 (0.64, 1.2, 0.68, 1), (0.81, 1.11, 0.24, 0.7), (1, 0.72, 0, 0)]
            case .squeal:
                [(0, 0.43, 0.1, 0), (0.14, 0.79, 0.5, 0.65), (0.4, 1.4, 1, 1),
                 (0.62, 1.22, 0.43, 0.78), (0.74, 0.54, 0.3, 0.13), (0.83, 0.89, 0.57, 0.64),
                 (1, 0.43, 0.1, 0)]
            case .question:
                [(0, 0.84, 0.4, 0), (0.06, 1.1, 0.56, 1), (0.33, 0.56, 0.2, 0.4),
                 (0.51, 0.69, 0.5, 0.85), (0.88, 1.57, 0.9, 1), (1, 1.38, 0.3, 0)]
            case .yowl:
                [(0, 0.4, 0.3, 0), (0.17, 0.73, 0.3, 0.65), (0.39, 1.17, 1, 1),
                 (0.65, 1.25, 0.74, 0.8), (0.83, 0.53, 0.37, 0.51), (1, 0.41, 0.1, 0)]
            case .roar:
                [(0, 0.45, 0, 0), (0.18, 0.82, 0.4, 0.5), (0.26, 1.67, 1, 1),
                 (0.54, 1.24, 0.9, 0.93), (0.75, 0.82, 0.77, 0.7), (0.93, 0.49, 0.22, 0.38),
                 (1, 0.39, 0, 0)]
            case .sputter:
                [(0, 0.59, 0.6, 0), (0.08, 1.16, 0.83, 0.85), (0.23, 0.76, 0, 0.14),
                 (0.3, 1.3, 1, 0.96), (0.43, 0.53, 0.1, 0), (0.6, 0.45, 0, 0),
                 (0.71, 1.1, 0.85, 1), (1, 0.76, 0.3, 0)]
            case .croak:
                [(0, 0.57, 0, 0), (0.1, 0.94, 0.21, 0.55), (0.27, 1.24, 0.97, 1),
                 (0.42, 0.67, 0.82, 0.83), (0.53, 0.55, 0.22, 0.33), (0.68, 0.96, 0.83, 0.96),
                 (0.92, 0.44, 0.1, 0.54), (1, 0.44, 0.1, 0)]
            case .giggle:
                [(0, 0.72, 0, 0), (0.07, 1.33, 1, 1), (0.26, 0.69, 0.4, 0),
                 (0.35, 1.13, 0.84, 0.8), (0.51, 0.59, 0, 0), (0.59, 1.09, 0.58, 0.6),
                 (0.77, 0.53, 0.1, 0.14), (0.84, 0.8, 0.5, 0.48), (1, 0.43, 0, 0)]
            case .meow:
                [(0, 0.58, 0, 0), (0.19, 0.96, 0.08, 0.6), (0.31, 1.32, 0.37, 1),
                 (0.54, 1.19, 1, 0.88), (0.7, 1.01, 0.79, 0.75), (0.88, 0.54, 0.32, 0.53),
                 (1, 0.4, 0, 0)]
            case .chitter:
                [(0, 1.23, 0.3, 0), (0.05, 0.98, 0.81, 1), (0.17, 0.7, 0.2, 0),
                 (0.25, 1.16, 0.6, 0.85), (0.38, 0.91, 0.34, 0), (0.5, 0.7, 0.3, 0),
                 (0.62, 1.4, 0.94, 1), (1, 0.58, 0.1, 0)]
            case .whimper:
                [(0, 0.59, 0, 0), (0.11, 1.09, 0.2, 0.55), (0.3, 0.78, 0, 0.2),
                 (0.63, 1.24, 0.65, 1), (0.84, 1.09, 0.2, 0.4), (1, 0.85, 0, 0)]
            case .screech:
                [(0, 0.6, 0.41, 0), (0.09, 1.44, 1, 1), (0.48, 0.91, 0.4, 0.8),
                 (0.74, 0.58, 0.1, 0.53), (0.83, 0.49, 0, 0.1), (0.9, 0.76, 0.61, 0.52),
                 (1, 0.4, 0.2, 0)]
            case .bellow:
                [(0, 0.56, 0.3, 0), (0.12, 0.86, 0.24, 0.7), (0.56, 1.23, 0.93, 1),
                 (0.81, 1.05, 0.81, 0.81), (0.92, 0.61, 0.37, 0.39), (1, 0.59, 0.1, 0)]
            case .snort:
                [(0, 0.51, 0, 0), (0.14, 0.83, 0.3, 0.77), (0.36, 0.55, 0.07, 0.15),
                 (0.46, 1.37, 0.99, 1), (0.61, 0.93, 0.63, 0.88), (1, 0.51, 0, 0)]
            case .hiss:
                [(0, 0.9, 0.1, 0), (0.32, 0.67, 0, 0.44), (0.55, 1.34, 0.88, 1),
                 (0.74, 1.53, 0.26, 0.76), (1, 0.72, 0.05, 0)]
            case .snore:
                [(0, 0.56, 0, 0), (0.34, 1.09, 0.59, 1), (0.5, 1.24, 0.29, 0.63),
                 (0.6, 0.69, 0.1, 0.07), (0.71, 0.59, 0.44, 0.64), (1, 0.55, 0.2, 0)]
            }
        }
    }

    private enum Texture {
        case soft, feather, water, scale, stone, shell, steam, spark, alloy, servo, glitch, spirit

        var traits: (grit: Double, breath: Double, flutter: Double, pulse: Double, metal: Double) {
            switch self {
            case .soft:    (0.08, 0.14,  8, 0.07, 0)
            case .feather: (0.12, 0.23, 32, 0.38, 0)
            case .water:   (0.15, 0.08, 12, 0.42, 0)
            case .scale:   (0.97, 0.74, 29, 0.63, 0)
            case .stone:   (1.21, 0.88, 43, 0.52, 0)
            case .shell:   (0.31, 1.18, 64, 0.97, 0.31)
            case .steam:   (0.12, 1.27, 15, 0.19, 0.13)
            case .spark:   (0.34, 0.30, 77, 0.41, 1.07)
            case .alloy:   (0.22, 0.12, 22, 0.22, 0.38)
            case .servo:   (0.11, 0.06, 38, 0.23, 1.95)
            case .glitch:  (0.19, 0.08, 27, 0.79, 1.58)
            case .spirit:  (0.12, 0.45, 11, 0.24, 0)
            }
        }

        // Relative strength of the direct call, throat and mouth resonances.
        var mix: (voice: Double, throat: Double, mouth: Double) {
            switch self {
            case .soft: (0.7, 0.64, 0.35)
            case .feather: (0.96, 0.31, 0.41)
            case .water: (0.62, 1.1, 0.16)
            case .scale: (0.19, 1.2, 1.07)
            case .stone: (0.11, 1.4, 0.77)
            case .shell: (0.16, 0.65, 1.16)
            case .steam: (0.63, 0.33, 0.83)
            case .spark: (0.43, 0.58, 1.26)
            case .alloy: (0.28, 1.1, 1.01)
            case .servo: (0.79, 0.73, 0.5)
            case .glitch: (0.52, 0.72, 0.77)
            case .spirit: (0.44, 0.72, 0.68)
            }
        }
    }

    /// A damped band-pass resonator for the two moving vowel formants.
    private struct Cavity {
        var low = 0.0, band = 0.0

        mutating func filter(_ input: Double, frequency: Double, damping: Double) -> Double {
            let f = 2 * sin((frequency < 0.20 ? frequency : 0.20) * .pi)
            low += f * band
            band += f * (input - low - damping * band)
            return band * damping
        }
    }

    /// Special calls use their own excitation and resonances, then share the
    /// same peak limiting as the other families. All state is per render.
    private enum Source { case locomotive, hawk, cat, frog }

    @_optimize(speed)
    private static func signature(_ source: Source, age: Double, rate: Double) -> [Float] {
        let seconds: Double
        switch source {
        case .locomotive: seconds = 1.28
        case .hawk: seconds = 0.67 + 0.21 * age
        case .cat: seconds = 0.61 + 0.23 * age
        case .frog: seconds = 0.53 + 0.26 * age
        }
        let count = Int(rate * seconds)
        var samples = [Float](repeating: 0, count: count)
        var seed = UInt32(87341), throat = Cavity(), mouth = Cavity()
        var phase = 0.0, slow = 0.0, wobble = 0.0, energy = 0.0
        let tau = 2 * Double.pi
        for i in 0..<count {
            let t = Double(i) / rate, u = Double(i) / Double(count - 1)
            seed = seed &* 1664525 &+ 1013904223
            let noise = Double(seed) / 2147483648 - 1
            slow += min(1, 750 / rate) * (noise - slow)
            wobble += (125 / rate) * (noise - wobble)
            let value: Double
            switch source {
            case .locomotive:
                // Accelerating, alternating exhaust strokes, valve clank and chassis rumble.
                let wheel = 2.75 * t + 1.04 * t * t
                let stroke = wheel - floor(wheel)
                let push = exp(-4.8 * stroke) * (1 - exp(-82 * stroke))
                let knock = exp(-32 * stroke) * (1 - exp(-200 * stroke))
                phase += tau * (61 + 16 * u + 3 * sin(tau * wheel)) / rate
                let engine = sin(phase) + 0.74 * sin(2 * phase) + 0.46 * sin(3 * phase)
                let steam = throat.filter(noise, frequency: (650 + 690 * push) / rate, damping: 0.68)
                let iron = mouth.filter(noise, frequency: 2110 / rate, damping: 0.12)
                let exhaust = (0.72 + 0.28 * cos(.pi * floor(wheel))) * exp(-2.4 * stroke)
                let piston = push * engine + exhaust * (1 - exp(-42 * stroke)) * (7 * steam + 3 * slow)
                let vent = max(0, (u - 0.68) * 3.1) * (0.6 * noise + 5 * iron)
                value = 0.40 * engine + piston + knock * (11 * iron + sin(phase * 8.1)) + vent
            case .hawk:
                // Quick upward scoop into a long falling, raspy raptor scream.
                let lift = 1 - exp(-34 * u)
                let glide = 0.57 + 0.61 * lift - 0.65 * pow(u, 1.45)
                let flutter = 0.035 * sin(tau * (20 + 10 * u) * t)
                phase += tau * (2010 - age * 810) * (glide + flutter + 0.24 * wobble) / rate
                let edge = sin(phase + 0.46 * sin(phase * 0.51)) + 0.38 * sin(phase * 2.015)
                let air = mouth.filter(noise, frequency: 2650 / rate, damping: 0.47)
                value = (edge + 0.98 * air) * lift * pow(1 - u, 0.54) * (1 + 0.2 * sin(phase * 0.09))
            case .cat:
                // A closed nasal onset, an open vowel and a rounded, descending finish.
                let open = 1 / (1 + exp(-41 * (u - 0.24)))
                let close = 1 / (1 + exp(-18 * (u - 0.67)))
                let jaw = open * (1 - close)
                let contour = 0.76 + 0.62 * open - 0.66 * close - 0.15 * u
                phase += tau * (524 - 204 * age) * (contour + 0.021 * sin(tau * 13 * t) + wobble * 0.31) / rate
                let oscillator = sin(phase + age * 0.29 * sin(phase / 2))
                let folds = tanh((1.4 + 5 * jaw) * oscillator) + 0.45 * sin(2 * phase)
                let nasal = throat.filter(folds, frequency: (520 + 550 * jaw) / rate, damping: 0.31)
                let vowel = mouth.filter(folds, frequency: (3180 - 760 * open - 1370 * close) / rate, damping: 0.19)
                let purr = 1 + (0.06 + 0.19 * age) * sin(tau * 24 * t)
                let voice = 0.26 * oscillator + 0.5 * nasal + 2.9 * vowel + 0.028 * noise
                value = voice * (0.25 + 0.75 * jaw) * purr
            case .frog:
                // Two throat-sac inflations. The older forms pulse lower and slower.
                let part = u < 0.47 ? u / 0.47 : (u - 0.47) / 0.53
                let sac = pow(max(0, sin(.pi * part)), 0.68)
                let rattle = 0.5 + 0.5 * sin(tau * (36 - 13 * age) * t)
                let base = (170 - 84 * age) * (u < 0.47 ? 1.08 : 0.92)
                phase += tau * base * (0.93 + 0.28 * sac - 0.26 * part + wobble * 0.18) / rate
                let buzz = tanh(3 * sin(phase) + 1.2 * sin(phase * 0.5)) + noise * 0.32
                let chest = throat.filter(buzz, frequency: (370 + 260 * sac - 154 * age) / rate, damping: 0.28)
                let rasp = mouth.filter(buzz, frequency: (1270 - 365 * age) / rate, damping: 0.36)
                value = sac * (0.19 + rattle * rattle) * (0.43 * buzz + 1.6 * chest + 1.25 * rasp)
            }
            let edge = min(1, t / 0.014, (1 - u) * 7)
            let v = edge * value
            energy += v * v
            samples[i] = Float(v)
        }
        limit(&samples, energy: energy)
        return samples
    }

    @_optimize(speed)
    private static func limit(_ samples: inout [Float], energy: Double) {
        let gain = 0.272 / sqrt(max(energy / Double(samples.count), 0.00001))
        for i in samples.indices {
            samples[i] = Float(0.9 * tanh(gain * Double(samples[i])))
        }
    }

    /// Render on the sound queue. No audio engine or random global state.
    @_optimize(speed)
    static func render(name: String, sampleRate: Double) -> [Float] {
        guard (8000...192000).contains(sampleRate) else { return [] }
        // A new catalog form without a profile can still use Tutoria’s call.
        let voice = families.first { $0.names.contains(name) } ?? families[0]
        let stage = voice.names.firstIndex(of: name) ?? 0
        let age = Double(stage) / Double(max(1, voice.names.count - 1))
        if name == "Chugernaut" { return signature(.locomotive, age: age, rate: sampleRate) }
        switch voice.names.first {
        case "Leafalon": return signature(.hawk, age: age, rate: sampleRate)
        case "Kittanium": return signature(.cat, age: age, rate: sampleRate)
        case "Flarva": return signature(.frog, age: age, rate: sampleRate)
        default: break
        }
        let pitch = voice.register * (1 - 0.52 * age)
        let size = voice.size * (1 + 0.38 * age)
        let count = Int(voice.duration * (1 + 0.27 * age) * sampleRate)
        let texture = voice.texture
        let traits = texture.traits
        let gains = texture.mix
        let roughness = traits.grit + 0.49 * age
        let bend = texture == .water ? 0.089 : (texture == .feather ? 0.063 : 0.021)
        let choppy = texture == .glitch
        let airy = texture == .spirit
        let whisper = voice.gesture == .hiss || voice.gesture == .snore
        let breath = traits.breath + 0.53 * age + (whisper ? 0.67 : 0)
        let radians = 2 * Double.pi / sampleRate
        let flutterRate = traits.flutter * (1 - 0.36 * age) * radians
        let gesture = voice.gesture.poses
        let echo = Int(0.076 * sampleRate)
        let jitterRate = 980 / sampleRate
        let leak = 420 / sampleRate
        var output = [Float](repeating: 0, count: count)
        var seed = name.utf8.reduce(UInt32(91)) { ($0 &* 16777619) ^ UInt32($1) }
        var throat = Cavity(), mouth = Cavity()
        var phase = 0.0, rasp = 0.0, flutter = 0.0, jitter = 0.0, dc = 0.0
        var energy = 0.0
        var start = 0
        for (a, b) in zip(gesture, gesture.dropFirst()) {
            // With maturity, open faster and spend longer on the release.
            let end = Int(Double(count) * b.time * (1 - age * 0.32 * (1 - b.time)))
            // Indexed loops avoid per-sample iterator overhead in Debug.
            var i = start
            while i < end {
                let u = Double(i - start) / Double(end - start - 1)
                let z = u * u * (3 - 2 * u)
                let jaw = a.jaw + (b.jaw - a.jaw) * z
                let pressure = a.pressure + (b.pressure - a.pressure) * z
                let speed = a.pitch + (b.pitch - a.pitch) * (0.4 * u + 0.6 * z)

                // The fold feed contains both turbulence and a slower, irregular
                // second vibration. The latter breaks up low roars and snarls.
                seed = seed &* 1664525 &+ 1013904223
                let noise = Double(seed) / 2147483648 - 1
                jitter += jitterRate * (noise - jitter)
                flutter += flutterRate * (0.74 + 0.44 * jaw + jitter)
                let trill = sin(flutter)
                let hz = pitch * speed * (1 + trill * bend + jitter * roughness)
                phase += hz * radians
                rasp += hz * radians * (0.48 + jitter * 0.2)
                let growl = roughness * sin(rasp)
                let ring = traits.metal * sin(phase * 2.73)
                let fold = sin(phase + ring + growl)
                let buzz = (0.4 + jaw) * (fold > 0 ? fold : 0) * sin(phase * 2)
                let wind = noise * breath * (2 - jaw)
                let source = fold + 1.39 * buzz + wind + 0.63 * growl
                let first = (510 + 740 * jaw) / (size * sampleRate)
                let second = (2560 - 770 * jaw) / (size * sampleRate)
                let body = throat.filter(source, frequency: first, damping: 0.38)
                let air = mouth.filter(source, frequency: second, damping: 0.23)
                var call = gains.voice * fold + gains.throat * body + gains.mouth * air + 0.024 * wind
                call *= pressure * (1 - 0.5 * traits.pulse * (1 - trill))
                if choppy, trill < 0 { call *= trill < -0.25 ? 0.06 : 1 + trill * 3.76 }
                if airy, i >= echo { call += 0.61 * Double(output[i - echo]) }
                dc += leak * (call - dc)
                let remaining = Double(count - i - 1) * 14 / Double(count)
                let fade = remaining < 1 ? remaining : 1
                let value = (call - dc) * fade
                energy += value * value
                output[i] = Float(value)
                i += 1
            }
            start = end
        }

        // Give the tiny peeps and the long bellows similar headroom. Round
        // extreme transients before mixing with combat and XP feedback.
        limit(&output, energy: energy)
        return output
    }
}
