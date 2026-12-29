import Foundation

@main
struct SnowAppearanceTests {
    static func main() {
        for intensity in ShadowSnowIntensity.allCases {
            for active in [false, true] {
                for locked in [false, true] {
                    for saving in [false, true] {
                        let state = ShadowSnowAppearance.active(intensity: intensity, appActive: active, locked: locked, energySaving: saving)
                        precondition((state != nil) == (active && !locked))
                        if let state {
                            precondition(state.intensity == intensity && state.energySaving == saving)
                        }
                    }
                }
            }
        }
        precondition(ShadowSnowAppearance.active(intensity: nil, appActive: true, locked: false, energySaving: false) == nil)
        for (width, height) in [(320.0, 568.0), (390.0, 844.0), (844.0, 390.0), (1024.0, 1366.0)] {
            func specs(_ intensity: ShadowSnowIntensity, saving: Bool = false, reduceMotion: Bool = false) -> [ShadowSnowParticleSpec] {
                ShadowSnowParticleSpec.make(width: width, height: height, intensity: intensity, energySaving: saving, reduceMotion: reduceMotion)
            }
            let light = specs(.light), normal = specs(.normal), heavy = specs(.heavy)
            precondition(!light.isEmpty && light.count < normal.count && normal.count < heavy.count)
            precondition(heavy.prefix(normal.count).elementsEqual(normal))
            let byHeight = normal.sorted { $0.phase < $1.phase }
            let neighbors = zip(byHeight, byHeight.dropFirst())
            let heightGaps = neighbors.map { Int((($1.phase - $0.phase) * 1000).rounded()) }
            let horizontalSteps = neighbors.map { Int((($1.x - $0.x) * 100).rounded()) }
            precondition(Set(heightGaps).count >= 8, "Start heights must not form equally spaced rows")
            precondition(Set(horizontalSteps).count >= 8, "Neighboring flakes must not repeat a fixed horizontal step")
            for intensity in ShadowSnowIntensity.allCases {
                let flakes = specs(intensity), reduced = specs(intensity, saving: true)
                precondition(!reduced.isEmpty && reduced.count < flakes.count)
                precondition(flakes.prefix(reduced.count).elementsEqual(reduced))
                precondition(specs(intensity, reduceMotion: true).isEmpty)
                precondition(specs(intensity, saving: true, reduceMotion: true).isEmpty)
                precondition(flakes == specs(intensity))
                precondition(Set(flakes.map(\.phase)).count == flakes.count)
                precondition(flakes.filter { $0.phase >= 0.1 && $0.phase <= 0.9 }.count >= flakes.count / 2)
                precondition(flakes.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.phase) && $0.size > 0 && $0.velocity > 0 && $0.opacity >= 0.5 })
                precondition(flakes.allSatisfy { (0.10...0.34).contains(abs($0.angularVelocity)) })
                precondition(flakes.contains { $0.angularVelocity < 0 } && flakes.contains { $0.angularVelocity > 0 })
            }
        }
        for size in [(0.0, 700.0), (400.0, 0.0), (-1.0, 5.0), (Double.infinity, 5.0)] {
            precondition(ShadowSnowParticleSpec.make(width: size.0, height: size.1, intensity: .heavy, energySaving: false, reduceMotion: false).isEmpty)
        }
        print("Snow: account/lifecycle gates, power, accessibility, initial distribution and geometry passed")
    }
}
