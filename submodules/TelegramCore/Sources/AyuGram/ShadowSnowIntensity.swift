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

/// Deterministic initial distribution: every flake starts at a distinct phase
/// across the visible screen rather than waiting for an emitter warm-up.
public struct ShadowSnowParticleSpec: Equatable {
    public let x: Double
    public let phase: Double
    public let size: Double
    public let velocity: Double
    public let drift: Double
    public let opacity: Double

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

        // Keep integer hashing and floating point conversion separate so both
        // supported Xcode toolchains can type-check this deterministically.
        func unit(_ index: Int, _ salt: Int) -> Double {
            let multiplier: Int = 67 + salt * 14
            let offset: Int = salt * 37 + 19
            let hash: Int = index * multiplier + offset
            let remainder: Int = hash % 997
            return Double(remainder) / 997.0
        }

        var particles: [Self] = []
        particles.reserveCapacity(count)
        for index in 0 ..< count {
            let x: Double = 0.025 + 0.95 * unit(index, 1)
            let phase: Double = (Double(index) + 0.5) / Double(count)
            let size: Double = 8.0 + 7.0 * unit(index, 2)
            let velocity: Double = 32.0 + 24.0 * unit(index, 3)
            let drift: Double = (unit(index, 4) - 0.5) * 28.0
            let opacity: Double = 0.50 + 0.35 * unit(index, 5)
            let particle = Self(x: x, phase: phase, size: size, velocity: velocity, drift: drift, opacity: opacity)
            particles.append(particle)
        }
        return particles
    }
}
