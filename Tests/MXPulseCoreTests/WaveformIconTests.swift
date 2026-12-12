import Testing
import Foundation
@testable import MXPulseCore

@Test func everyCatalogIconParsesCompletely() {
    for w in WaveformCatalog.all {
        let commands = parseIconPath(w.iconPath)
        #expect(commands.count >= 2, "\(w.name)")
        // Every number in the path is used: an unknown command would stop the parse early.
        let numbers = w.iconPath.split(whereSeparator: { !($0.isNumber || $0 == ".") }).count
        let used = commands.reduce(0) { total, c in
            switch c { case .move, .line: return total + 2; case .curve: return total + 6 }
        }
        let shorthand = w.iconPath.filter { "HV".contains($0) }.count        // H and V give one number for a two-number line
        let smooth = w.iconPath.filter { $0 == "S" }.count * 2              // S gives four numbers for a six-number curve
        #expect(used == numbers + shorthand + smooth, "\(w.name)")
    }
}
@Test func horizontalAndVerticalBecomeLines() {
    #expect(parseIconPath("M2 12H12V4H26") == [.move(2, 12), .line(12, 12), .line(12, 4), .line(26, 4)])
}
@Test func smoothCurveReflectsThePreviousControlPoint() {
    let c = parseIconPath("M2 8C5 0 8 0 11 8S17 16 20 8")
    #expect(c == [.move(2, 8), .curve(c1x: 5, c1y: 0, c2x: 8, c2y: 0, x: 11, y: 8),
                  .curve(c1x: 14, c1y: 16, c2x: 17, c2y: 16, x: 20, y: 8)])
}
@Test func aSmoothCurveAfterALineStartsAtTheCurrentPoint() {
    #expect(parseIconPath("M0 0L4 4S8 8 10 4").last == .curve(c1x: 4, c1y: 4, c2x: 8, c2y: 8, x: 10, y: 4))
}
@Test func commandsRepeatAndSubpathsRestart() {
    #expect(parseIconPath("M14 8V2M14 8L20 4") == [.move(14, 8), .line(14, 2), .move(14, 8), .line(20, 4)])
    #expect(parseIconPath("M0 0L1 1 2 2") == [.move(0, 0), .line(1, 1), .line(2, 2)])
}
@Test func decimalsAreRead() {
    #expect(parseIconPath("M11 8L13 5.5") == [.move(11, 8), .line(13, 5.5)])
}
@Test func anUnknownCommandStopsTheParse() {
    #expect(parseIconPath("M0 0L1 1A5 5 0 0 1 9 9L3 3") == [.move(0, 0), .line(1, 1)])
    #expect(parseIconPath("").isEmpty)
}
