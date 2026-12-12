import SwiftUI
import MXPulseCore

/// The small line drawing that stands for a waveform, used instead of its number.
struct WaveformIcon: View {
    let id: UInt8
    var width: CGFloat = 30

    init(_ id: UInt8, width: CGFloat = 30) {
        self.id = id
        self.width = width
    }

    var body: some View {
        IconShape(commands: parseIconPath(WaveformCatalog.info(id)?.iconPath ?? ""))
            .stroke(style: StrokeStyle(lineWidth: 1.7 * width / 28, lineCap: .round, lineJoin: .round))
            .frame(width: width, height: width * 16 / 28)
            .accessibilityHidden(true)
    }
}

/// Icon paths are drawn in a 28 by 16 box and scaled to fit.
private struct IconShape: Shape {
    let commands: [IconPathCommand]

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 28, sy = rect.height / 16
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        for command in commands {
            switch command {
            case .move(let x, let y): path.move(to: point(x, y))
            case .line(let x, let y): path.addLine(to: point(x, y))
            case .curve(let c1x, let c1y, let c2x, let c2y, let x, let y):
                path.addCurve(to: point(x, y), control1: point(c1x, c1y), control2: point(c2x, c2y))
            }
        }
        return path
    }
}
