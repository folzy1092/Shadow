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
