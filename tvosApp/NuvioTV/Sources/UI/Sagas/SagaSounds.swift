import AVFoundation
import Foundation

/// El clic de las sagas: el mapa se mueve con su propio control, así que tvOS no hace el sonido
/// de foco por sí solo. Los sonidos se arman en memoria (no hay archivos) y se pueden apagar en
/// Ajustes › Inicio › Sagas.
@MainActor
enum SagaSounds {
    private static var movePlayers: [AVAudioPlayer] = []
    private static var selectPlayers: [AVAudioPlayer] = []
    private static var nextMove = 0
    private static var nextSelect = 0

    static func move() { play(select: false) }
    static func select() { play(select: true) }

    private static func play(select: Bool) {
        guard SagaSettings.navigationSound else { return }
        if movePlayers.isEmpty { prepare() }
        let pool = select ? selectPlayers : movePlayers
        guard !pool.isEmpty else { return }
        let index: Int
        if select {
            index = nextSelect % pool.count
            nextSelect += 1
        } else {
            index = nextMove % pool.count
            nextMove += 1
        }
        let player = pool[index]
        player.currentTime = 0
        player.play()
    }

    private static func prepare() {
        let move = tick(frequency: 2_600, duration: 0.032, decay: 140, volume: 0.42)
        let select = tick(frequency: 1_500, duration: 0.06, decay: 70, volume: 0.5)
        movePlayers = (0..<4).compactMap { _ in player(move) }
        selectPlayers = (0..<2).compactMap { _ in player(select) }
    }

    private static func player(_ data: Data) -> AVAudioPlayer? {
        guard let player = try? AVAudioPlayer(data: data) else { return nil }
        player.volume = 1
        player.prepareToPlay()
        return player
    }

    /// Un golpecito corto: un tono que se apaga rápido con un poco de ruido al inicio, como el foco de tvOS.
    private static func tick(frequency: Double, duration: Double, decay: Double, volume: Double) -> Data {
        let rate = 44_100
        let count = Int(Double(rate) * duration)
        var noise: UInt32 = 0x1234_5678
        var samples = [Int16](repeating: 0, count: count)
        let omega: Double = 2.0 * Double.pi * frequency
        let peak: Double = Double(Int16.max)
        for i in 0..<count {
            let t: Double = Double(i) / Double(rate)
            noise = noise &* 1_664_525 &+ 1_013_904_223
            let white: Double = Double(Int32(bitPattern: noise)) / Double(Int32.max)
            let attack: Double = min(1.0, t / 0.0015)
            let envelope: Double = attack * exp(-decay * t)
            let low: Double = sin(omega * t) * 0.8
            let high: Double = sin(omega * 2.01 * t) * 0.2
            let click: Double = white * exp(-900.0 * t) * 0.35
            let mixed: Double = ((low + high) * envelope + click) * volume
            let clamped: Double = max(-1.0, min(1.0, mixed))
            samples[i] = Int16(clamped * peak)
        }
        return wav(samples, rate: rate)
    }

    private static func wav(_ samples: [Int16], rate: Int) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let byteCount = samples.count * 2
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + byteCount))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(rate)); append(UInt32(rate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(UInt32(byteCount))
        for sample in samples { append(sample) }
        return data
    }
}
