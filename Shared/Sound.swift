import AVFoundation
import AudioToolbox
import UIKit
import KlavaCore

/// Звуки клавиш синтезируются на лету: записей в приложении нет.
final class SoundEngine {
    struct Preset { let id, title, note: String; let voice: Voice }
    struct Voice {
        var tones: [(f: Double, d: Double, a: Double)] = []   // частота, затухание, громкость
        var noise = 0.0, noiseDecay = 0.004, cutoff = 4000.0, sweep = 0.0
        var second = 0.0, secondAt = 0.0                      // второй удар (возврат клавиши)
    }
    static let presets: [Preset] = [
        .init(id: "apple", title: "Как у Apple", note: "Обычный щелчок iPhone", voice: Voice()),
        .init(id: "juicy", title: "Сочная", note: "Глухой и плотный удар", voice: Voice(tones: [(190, 0.022, 0.9), (420, 0.012, 0.5)], noise: 0.5, noiseDecay: 0.006, cutoff: 1800)),
        .init(id: "mech", title: "Механика", note: "Удар и возврат клавиши", voice: Voice(tones: [(310, 0.014, 0.5), (1450, 0.006, 0.3), (2900, 0.003, 0.2)], noise: 0.7, noiseDecay: 0.004, cutoff: 5200, second: 0.45, secondAt: 0.055)),
        .init(id: "cream", title: "Кремовая", note: "Гладкая, без звона", voice: Voice(tones: [(260, 0.02, 0.8), (520, 0.01, 0.25)], noise: 0.25, noiseDecay: 0.008, cutoff: 1200)),
        .init(id: "click", title: "Щёлкающая", note: "Звонкий щелчок на каждой клавише", voice: Voice(tones: [(3400, 0.004, 0.7), (2100, 0.006, 0.4)], noise: 0.6, noiseDecay: 0.002, cutoff: 9000, second: 0.6, secondAt: 0.03)),
        .init(id: "deep", title: "Глубокая", note: "Низкая и тяжёлая", voice: Voice(tones: [(110, 0.035, 1), (230, 0.018, 0.4)], noise: 0.35, noiseDecay: 0.007, cutoff: 900)),
        .init(id: "typewriter", title: "Печатная машинка", note: "Металлический удар", voice: Voice(tones: [(780, 0.02, 0.35), (2350, 0.018, 0.25), (4100, 0.012, 0.18)], noise: 1, noiseDecay: 0.007, cutoff: 6500, second: 0.3, secondAt: 0.045)),
        .init(id: "crisp", title: "Чёткая", note: "Короткая и сухая", voice: Voice(tones: [(900, 0.004, 0.5)], noise: 0.8, noiseDecay: 0.0025, cutoff: 5000)),
        .init(id: "button", title: "Кнопка", note: "Как хороший переключатель", voice: Voice(tones: [(1250, 0.007, 0.6), (620, 0.01, 0.4)], noise: 0.3, noiseDecay: 0.003, cutoff: 3500, second: 0.5, secondAt: 0.04)),
        .init(id: "quiet", title: "Тихая", note: "Мягкая, для ночи", voice: Voice(tones: [(240, 0.012, 0.25)], noise: 0.12, noiseDecay: 0.006, cutoff: 1000)),
        .init(id: "bubbles", title: "Пузырьки", note: "Лопаются под пальцами", voice: Voice(tones: [(520, 0.03, 0.8)], cutoff: 2000, sweep: 26)),
    ]
    enum Key { case letter, delete, modifier, low }

    // engine, players, буферы и settings живут только в очереди queue; live читает главный поток
    private lazy var engine = AVAudioEngine()
    private let queue = DispatchQueue(label: "klava.sound", qos: .userInteractive)
    private var live = Settings(), setup: DispatchWorkItem?
    /// Без «Полного доступа» системный звук недоступен и только тормозит, поэтому щёлкаем штатным способом.
    var restricted = false
    private var players: [AVAudioPlayerNode] = [], next = 0
    private var normal: [AVAudioPCMBuffer] = [], low: [AVAudioPCMBuffer] = [], chime: AVAudioPCMBuffer?
    private var settings = Settings(), running = false
    private static let rate = 44100.0
    private let format = AVAudioFormat(standardFormatWithSampleRate: SoundEngine.rate, channels: 1)!

    private static func signature(_ s: Settings) -> String { "\(s.soundPreset)|\(s.pitch)|\(s.length)|\(s.liveliness)|\(s.customSound ?? "")" }

    func configure(_ s: Settings) {
        live = s; setup?.cancel()
        let w = DispatchWorkItem { [self] in
            let fresh = normal.isEmpty || SoundEngine.signature(s) != SoundEngine.signature(settings)
            settings = s
            if s.soundPreset != "apple", fresh { render() }
            if s.fixSound, chime == nil { chime = buffer(SoundEngine.chimeSamples()) }
            if (s.keySound && s.soundPreset != "apple") || s.fixSound { start() } else { halt() }
        }
        setup = w; queue.async(execute: w)
    }
    func stop() { queue.async { self.halt() } }

    private func start() {
        engine.mainMixerNode.outputVolume = Float(settings.volume)
        guard !engine.isRunning else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        if players.isEmpty { for _ in 0..<6 { let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: format); players.append(p) } }
        engine.prepare()
        do { try engine.start(); running = engine.isRunning; if running { players.forEach { $0.play() } } } catch { running = false }
    }
    private func halt() { guard !players.isEmpty else { return }; if engine.isRunning { engine.stop() }; running = false }

    func play(_ k: Key) {
        guard live.keySound else { return }
        if restricted { UIDevice.current.playInputClick(); return }
        if live.soundPreset == "apple" { queue.async { AudioServicesPlaySystemSound(k == .delete ? 1155 : k == .letter ? 1104 : 1156) }; return }
        queue.async { [self] in
            if !engine.isRunning { start() }
            let set = settings.lowSpace && k != .letter ? low : normal
            if running, let b = set.randomElement() { fire(b) }
        }
    }
    func playFix() { guard live.fixSound, !restricted else { return }; queue.async { [self] in if !engine.isRunning { start() }; if running, let c = chime { fire(c) } } }
    private func fire(_ b: AVAudioPCMBuffer) { guard engine.isRunning, !players.isEmpty else { return }; let p = players[next]; next = (next + 1) % players.count; p.scheduleBuffer(b, at: nil, options: .interrupts); if !p.isPlaying { p.play() } }

    // MARK: синтез
    private func render() {
        let live = settings.liveliness, pitch = pow(2, (settings.pitch - 0.5) * 1.8)
        var source: [Float]?
        if settings.soundPreset == "custom", let n = settings.customSound { source = SoundEngine.load(Store.folder.appendingPathComponent(n)) }
        let voice = SoundEngine.presets.first { $0.id == settings.soundPreset }?.voice ?? SoundEngine.presets[1].voice
        func make(_ scale: Double) -> [AVAudioPCMBuffer] {
            (0..<6).compactMap { _ in
                let p = pitch * scale * (1 + Double.random(in: -0.16...0.16) * live), g = 1 - Double.random(in: 0...0.45) * live
                let x = source.map { SoundEngine.resample($0, p, length: settings.length) } ?? SoundEngine.synth(voice, pitch: p, length: 0.35 + settings.length * 0.9)
                return buffer(x.map { $0 * Float(g) })
            }
        }
        normal = make(1); low = make(0.72)
    }
    private func buffer(_ x: [Float]) -> AVAudioPCMBuffer? {
        guard !x.isEmpty, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(x.count)) else { return nil }
        b.frameLength = b.frameCapacity; x.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: x.count) }
        return b
    }
    private static func normalize(_ x: [Float], _ peak: Float = 0.8) -> [Float] { let m = x.map(abs).max() ?? 0; return m > 0 ? x.map { $0 / m * peak } : x }

    static func synth(_ v: Voice, pitch: Double, length: Double) -> [Float] {
        let n = Int(rate * min(0.4, 0.09 * length + v.secondAt + 0.05)); var out = [Double](repeating: 0, count: n)
        func hit(_ at: Int, _ gain: Double, _ up: Double) {
            var lp = 0.0; let k = 1 - exp(-2 * .pi * v.cutoff * pitch * up / rate)
            var phase = [Double](repeating: 0, count: v.tones.count)
            for i in at..<n {
                let t = Double(i - at) / rate, attack = min(1, t / 0.0006)
                var s = 0.0
                for (j, o) in v.tones.enumerated() {
                    phase[j] += 2 * .pi * o.f * pitch * up * (1 + v.sweep * t) / rate
                    s += sin(phase[j]) * o.a * exp(-t / (o.d * length))
                }
                lp += k * (Double.random(in: -1...1) - lp)
                out[i] += gain * attack * (s + lp * v.noise * 2 * exp(-t / (v.noiseDecay * length)))
            }
        }
        hit(0, 1, 1); if v.second > 0 { hit(Int(v.secondAt * rate), v.second, 1.25) }
        let fade = min(400, n); for i in 0..<fade { out[n - 1 - i] *= Double(i) / Double(fade) }
        let quiet = v.tones.reduce(v.noise) { $0 + $1.a } < 0.5
        return normalize(out.map(Float.init), quiet ? 0.3 : 0.8)
    }
    private static func chimeSamples() -> [Float] {
        let n = Int(rate * 0.55)
        return normalize((0..<n).map { i -> Float in
            let t = Double(i) / rate
            let tones: [(f: Double, d: Double, a: Double)] = [(2093, 0.16, 1), (3136, 0.11, 0.5), (5274, 0.06, 0.3)]; var s = 0.0
            for o in tones { s += sin(2 * Double.pi * o.f * t) * o.a * exp(-t / o.d) }
            return Float(s * min(1, t / 0.001) * (1 - Double(i) / Double(n)))
        }, 0.35)
    }
    /// Свой звук: обрезается тишина в начале, длина до 0,6 с, громкость выравнивается.
    static func load(_ u: URL) -> [Float]? {
        guard let f = try? AVAudioFile(forReading: u), let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(min(f.length, Int64(f.processingFormat.sampleRate * 5)))),
              (try? f.read(into: b, frameCount: b.frameCapacity)) != nil, let d = b.floatChannelData, b.frameLength > 0 else { return nil }
        let ch = Int(f.processingFormat.channelCount), mono = (0..<Int(b.frameLength)).map { i in (0..<ch).reduce(Float(0)) { $0 + d[$1][i] } / Float(ch) }
        let peak = mono.map(abs).max() ?? 0; guard peak > 0 else { return nil }
        let start = max(0, (mono.firstIndex { abs($0) > peak * 0.05 } ?? 0) - 20)
        let cut = Array(mono[start..<min(mono.count, start + Int(f.processingFormat.sampleRate * 0.6))])
        return normalize(resample(cut, f.processingFormat.sampleRate / rate, length: 1))
    }
    static func resample(_ x: [Float], _ step: Double, length: Double) -> [Float] {
        let n = Int(Double(x.count) / step * (0.15 + 0.85 * min(1, length))); guard n > 1, x.count > 1 else { return x }
        return (0..<n).map { i in
            let p = Double(i) * step, k = min(x.count - 2, Int(p)), t = Float(min(1, p - Double(k)))
            return (x[k] * (1 - t) + x[k + 1] * t) * min(1, Float(n - i) / 200)
        }
    }
}
