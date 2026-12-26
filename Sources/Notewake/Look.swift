import AppKit
import SwiftUI

/// Notewake's own palette: cold water, dark ink, one flare of orange for anything live.
enum Look {
    static func pair(_ l: UInt32, _ d: UInt32) -> Color {
        func c(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c(d) : c(l) })
    }
    static let page = pair(0xFFFFFF, 0x12181E), shore = pair(0xEDF2F6, 0x0C1116), ink = pair(0x14222E, 0xE8EEF3)
    static let soft = pair(0x5B6B78, 0x8E9DAA), hair = pair(0xD9E2E9, 0x232D36), deep = pair(0x1C5D86, 0x6DB6E3), wash = pair(0xE2EEF6, 0x18303F), flare = pair(0xD9480F, 0xFF7A45)
}

/// The meeting as a wake: loudness over time, with a marker where each of your own notes was typed. Click to jump.
struct Ribbon: View {
    let levels: [Float], marks: [Double], duration: Double, live: Bool, focus: Double?
    let jump: (Double) -> Void
    var body: some View {
        GeometryReader { g in
            Canvas { ctx, size in
                let mid = size.height / 2, step: CGFloat = 4, n = max(1, Int(size.width / step)), span = max(duration, live ? 60 : 1)
                for i in 0..<n {
                    let a = Double(i) / Double(n) * span, b = Double(i + 1) / Double(n) * span
                    let lo = Int(a), hi = max(lo + 1, Int(b)), v = lo < levels.count ? levels[lo..<min(hi, levels.count)].max() ?? 0 : -1
                    let h = v < 0 ? 1.5 : max(2, CGFloat(v).squareRoot() * (size.height - 12))
                    ctx.fill(Path(roundedRect: CGRect(x: CGFloat(i) * step, y: mid - h / 2, width: 2, height: h), cornerRadius: 1), with: .color(v < 0 ? Look.hair : Look.deep.opacity(0.55)))
                }
                for m in marks {
                    let x = CGFloat(m / span) * size.width
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 1.5, height: size.height)), with: .color(Look.flare)); ctx.fill(Path(ellipseIn: CGRect(x: x - 2.25, y: 0, width: 6, height: 6)), with: .color(Look.flare))
                }
                if let focus { ctx.fill(Path(CGRect(x: CGFloat(focus / span) * size.width, y: 0, width: 1.5, height: size.height)), with: .color(Look.ink)) }
            }
            .contentShape(Rectangle())
            .onTapGesture { p in if duration > 0 { jump(Double(p.x / g.size.width) * max(duration, live ? 60 : 1)) } }
        }
        .frame(height: 34)
        .accessibilityElement().accessibilityLabel("Meeting timeline, \(marks.count) of your notes marked")
    }
}

struct Pill: ButtonStyle {
    var tint = Look.ink, filled = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 12.5, weight: .semibold)).padding(.horizontal, 12).frame(height: 28)
            .foregroundStyle(filled ? Look.page : tint).background(filled ? tint : Look.wash.opacity(0.7), in: RoundedRectangle(cornerRadius: 7))
            .opacity(c.isPressed ? 0.7 : 1).contentShape(Rectangle())
    }
}
