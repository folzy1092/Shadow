import Foundation
import CoreGraphics

@main
struct RoundButtonLayoutTests {
    static func main() {
        let circle = CGRect(x: 16, y: 1, width: 31, height: 31)
        for width: CGFloat in [320, 390, 430, 768] {
            for rightInset: CGFloat in [0, 20, 44] {
                let edge = width - rightInset
                let counter = CGRect(x: edge - 64, y: 600, width: 64, height: 38)
                func frame(_ visible: Bool, camera: CGRect? = nil) -> CGRect {
                    return shadowRoundVideoButtonFrame(counterFrame: counter, counterCircleFrame: circle, counterVisible: visible, cameraFrame: camera, edgeInset: 16, buttonSize: 40, spacing: 8)
                }
                let empty = frame(false)
                precondition(empty.maxX == edge - 16 && empty.midY == counter.minY + circle.midY)
                let selected = frame(true)
                precondition(selected.maxX <= counter.minX && selected.midY == empty.midY)
                precondition(empty.minX > selected.minX && empty.size == selected.size)
                for visible in [false, true] {
                    for cameraX in [edge - 46, edge - 96] {
                        let camera = CGRect(x: cameraX, y: 595, width: 44, height: 44)
                        let occupied = frame(visible, camera: camera)
                        precondition(occupied.maxX <= camera.minX - 8)
                        precondition(!visible || occupied.maxX <= counter.minX)
                        precondition(occupied.minX > 56 && occupied.size == CGSize(width: 40, height: 40))
                    }
                }
                let differentRow = CGRect(x: empty.minX, y: empty.maxY + 10, width: 44, height: 44)
                precondition(frame(false, camera: differentRow) == empty)
            }
        }
        print("Round button: free corner, selection, camera and reserved-corner geometry passed.")
    }
}
