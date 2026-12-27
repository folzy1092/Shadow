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
        let areaScale = min(1.8, max(0.65, (width / 390.0) * (height / 844.0)))
        let count = max(6, min(112, Int((base * areaScale * (energySaving ? 0.33 : 1.0)).rounded())))
        func unit(_ index: Int, _ salt: Int) -> Double {
            Double((index * (67 + salt * 14) + salt * 37 + 19) % 997) / 997.0
        }
        return (0 ..< count).map { index in
            Self(x: 0.025 + 0.95 * unit(index, 1), phase: (Double(index) + 0.5) / Double(count), size: 8.0 + 7.0 * unit(index, 2), velocity: 32.0 + 24.0 * unit(index, 3), drift: (unit(index, 4) - 0.5) * 28.0, opacity: 0.50 + 0.35 * unit(index, 5))
        }
    }
}
