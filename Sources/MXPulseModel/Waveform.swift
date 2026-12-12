import Foundation

/// One of the vibrations built into the mouse. The mouse only plays these; it cannot be given a shape.
public struct WaveformInfo: Identifiable, Equatable, Sendable {
    /// The number the mouse knows the waveform by.
    public let id: UInt8
    /// The English name other open projects use for it. The mouse itself does not report names.
    /// The icons, not the names, follow how each one felt to the person who tried them (2026-12-13).
    public let name: String
    /// Roughly how long it vibrates, as measured on a real mouse with `MXPulseProbe measure`.
    /// The shortest ones end before the mouse can even answer, so 30 means "30 ms or less".
    public let approxDurationMs: Int?
    /// A small line drawing for the waveform: an SVG path in a 28 by 16 box.
    public let iconPath: String

    /// The name as people read it: with spaces.
    public var displayName: String { name.replacingOccurrences(of: "_", with: " ") }

    public init(id: UInt8, name: String, approxDurationMs: Int?, iconPath: String) {
        self.id = id; self.name = name; self.approxDurationMs = approxDurationMs; self.iconPath = iconPath
    }
}

public enum WaveformCatalog {
    /// The sixteen waveforms an MX Master 4 reported supporting (firmware RBM27.03).
    public static let all: [WaveformInfo] = [
        .init(id: 0, name: "sharp_state_change", approxDurationMs: 130, iconPath: "M2 4H13V12H26"),
        .init(id: 1, name: "damp_state_change", approxDurationMs: 130, iconPath: "M2 4H9C13 4 13 12 17 12H26"),
        .init(id: 2, name: "sharp_collision", approxDurationMs: 30, iconPath: "M2 12H12L14 3L16 12H26"),
        .init(id: 3, name: "damp_collision", approxDurationMs: 30, iconPath: "M2 12H9C12 12 12 4 14 4S16 12 19 12H26"),
        .init(id: 4, name: "subtle_collision", approxDurationMs: 30, iconPath: "M2 12H12L14 8L16 12H26"),
        .init(id: 5, name: "happy_alert", approxDurationMs: 920, iconPath: "M2 8H3M6 8H7M10 8H11M14 8H15M18 8L19 4L20 12L21 4L22 12L23 4L24 12L25 8"),
        .init(id: 6, name: "angry_alert", approxDurationMs: 1120, iconPath: "M2 8C4 2 6 2 8 8S12 14 14 8M16 11V5M18.5 11V5M21 11V5M23.5 11V5M26 11V5"),
        .init(id: 7, name: "completed", approxDurationMs: 410, iconPath: "M4 9L10 14L24 3"),
        .init(id: 8, name: "square", approxDurationMs: 560, iconPath: "M3 2V12C6 4 9 4 12 12C14 7 16 7 18 12C19 10 21 10 22 12H26"),
        .init(id: 9, name: "wave", approxDurationMs: 770, iconPath: "M2 8C5 0 8 0 11 8S17 16 20 8S24 3 26 6"),
        .init(id: 10, name: "firework", approxDurationMs: 590, iconPath: "M14 8V2M14 8L20 4M14 8L22 9M14 8L19 14M14 8L9 14M14 8L6 9M14 8L8 4"),
        .init(id: 11, name: "mad", approxDurationMs: 270, iconPath: "M2 8L4 6L6 10L8 5L10 11L12 4L14 12L16 3L18 13L20 2L22 14L24 8H26"),
        .init(id: 12, name: "knock", approxDurationMs: 690, iconPath: "M2 12H7V5H10V12H16V5H19V12H26"),
        .init(id: 13, name: "jingle", approxDurationMs: 1830, iconPath: "M3 13V3M7 13V5M10 13V7M13 13V9M16 13V11M21 13V4M25 13V8"),
        .init(id: 14, name: "ringing", approxDurationMs: 820, iconPath: "M2 8L3 4L5 12L7 4L9 12L10 8H16L17 4L19 12L21 4L23 12L24 8H26"),
        .init(id: 27, name: "faint_collision", approxDurationMs: 30, iconPath: "M2 12H12.5L14 10L15.5 12H26"),   // our own name: no project names it; an even smaller collision
    ]

    public static func info(_ id: UInt8) -> WaveformInfo? { all.first { $0.id == id } }
}

/// One drawing step of a waveform icon, in absolute coordinates.
public enum IconPathCommand: Equatable, Sendable {
    case move(Double, Double)
    case line(Double, Double)
    case curve(c1x: Double, c1y: Double, c2x: Double, c2y: Double, x: Double, y: Double)
}

/// Reads the small part of SVG path syntax the icons use: absolute `M L H V C S`. Anything else
/// ends the drawing there.
public func parseIconPath(_ d: String) -> [IconPathCommand] {
    var tokens: [String] = []
    var number = ""
    for ch in d {
        if ch.isNumber || ch == "." || ch == "-" {
            number.append(ch)
        } else {
            if !number.isEmpty { tokens.append(number); number = "" }
            if ch.isLetter { tokens.append(String(ch)) }
        }
    }
    if !number.isEmpty { tokens.append(number) }

    var commands: [IconPathCommand] = []
    var x = 0.0, y = 0.0
    var lastControl: (Double, Double)?      // the second control point of the curve just drawn
    var index = 0
    var command = ""
    func take(_ count: Int) -> [Double]? {
        guard index + count <= tokens.count else { return nil }
        let values = tokens[index..<index + count].compactMap(Double.init)
        guard values.count == count else { return nil }
        index += count
        return values
    }
    while index < tokens.count {
        if tokens[index].first?.isLetter == true {
            command = tokens[index]
            index += 1
        } else if command == "M" {
            command = "L"                    // further pairs after a move are lines
        }
        var control: (Double, Double)?
        switch command {
        case "M":
            guard let v = take(2) else { return commands }
            x = v[0]; y = v[1]; commands.append(.move(x, y))
        case "L":
            guard let v = take(2) else { return commands }
            x = v[0]; y = v[1]; commands.append(.line(x, y))
        case "H":
            guard let v = take(1) else { return commands }
            x = v[0]; commands.append(.line(x, y))
        case "V":
            guard let v = take(1) else { return commands }
            y = v[0]; commands.append(.line(x, y))
        case "C":
            guard let v = take(6) else { return commands }
            commands.append(.curve(c1x: v[0], c1y: v[1], c2x: v[2], c2y: v[3], x: v[4], y: v[5]))
            control = (v[2], v[3]); x = v[4]; y = v[5]
        case "S":
            guard let v = take(4) else { return commands }
            // The first control point mirrors the previous curve's second one.
            let c1 = lastControl.map { (2 * x - $0.0, 2 * y - $0.1) } ?? (x, y)
            commands.append(.curve(c1x: c1.0, c1y: c1.1, c2x: v[0], c2y: v[1], x: v[2], y: v[3]))
            control = (v[0], v[1]); x = v[2]; y = v[3]
        default:
            return commands
        }
        lastControl = control
    }
    return commands
}
