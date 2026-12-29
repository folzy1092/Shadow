public enum ShadowSnowIntensity: Int32, CaseIterable {
    case light
    case normal
    case heavy

    public var title: String {
        switch self {
        case .light: return "Лёгкий"
        case .normal: return "Обычный"
        case .heavy: return "Сильный"
        }
    }
}


/// The selected intensity survives a temporary power-saving reduction. Background
/// and the app lock suppress the overlay altogether; power-saving does not.
public struct ShadowSnowAppearance: Equatable {
    public var intensity: ShadowSnowIntensity
    public var energySaving: Bool

    public init(intensity: ShadowSnowIntensity, energySaving: Bool) {
        self.intensity = intensity
        self.energySaving = energySaving
    }

    public static func active(intensity: ShadowSnowIntensity?, appActive: Bool, locked: Bool, energySaving: Bool) -> Self? {
        guard let intensity, appActive, !locked else { return nil }
        return Self(intensity: intensity, energySaving: energySaving)
    }
}

/// A reproducible scatter of flakes with independent positions and speeds.
public struct ShadowSnowParticleSpec: Equatable {
    public let x: Double
    public let phase: Double
    public let size: Double
    public let velocity: Double
    public let drift: Double
    public let opacity: Double
    public let angularVelocity: Double

    public static func make(width: Double, height: Double, intensity: ShadowSnowIntensity, energySaving: Bool, reduceMotion: Bool) -> [Self] {
        guard !reduceMotion, width.isFinite, height.isFinite, width > 0, height > 0 else { return [] }
        let base: Double
        switch intensity {
        case .light: base = 26
        case .normal: base = 45
        case .heavy: base = 72
        }
        let widthScale: Double = width / 390.0
        let heightScale: Double = height / 844.0
        let area: Double = widthScale * heightScale
        let areaScale: Double = min(1.8, max(0.65, area))
        let powerScale: Double = energySaving ? 0.33 : 1.0
        let scaledCount: Double = base * areaScale * powerScale
        let count: Int = max(6, min(112, Int(scaledCount.rounded())))

        // SplitMix64 keeps the scatter reproducible and avoids repeated rows and diagonals.
        // The sequence starts at the same seed so density changes can keep existing flakes.
        var state: UInt64 = 0xD1B5_4A32_D192_ED03
        func unit() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            value ^= value >> 31
            return Double(value >> 11) / 9_007_199_254_740_992.0
        }

        var particles: [Self] = []
        particles.reserveCapacity(count)
        for _ in 0 ..< count {
            let x: Double = unit()
            let phase: Double = unit()
            let depth: Double = unit()
            let size: Double = 5.0 + 9.0 * depth * depth
            let velocity: Double = 19.0 + 16.0 * depth + 8.0 * unit()
            let sway: Double = 12.0 + 18.0 * unit()
            let drift: Double = unit() < 0.5 ? -sway : sway
            let opacity: Double = 0.50 + 0.23 * depth
            let spin: Double = 0.10 + 0.24 * unit()
            let angularVelocity: Double = unit() < 0.5 ? -spin : spin
            let particle = Self(x: x, phase: phase, size: size, velocity: velocity, drift: drift, opacity: opacity, angularVelocity: angularVelocity)
            particles.append(particle)
        }
        return particles
    }
}
