import AppKit
import SwiftUI

/// Warm paper, soft black ink, serif titles, one flare of orange for anything live.
enum Look {
    static func pair(_ l: UInt32, _ d: UInt32) -> Color {
        func c(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c(d) : c(l) })
    }
    static let page = pair(0xFDFCF9, 0x1B1A18), shore = pair(0xF5F3EE, 0x151412), ink = pair(0x25231F, 0xEDEAE4), card = pair(0xFFFFFF, 0x262421)
    static let soft = pair(0x7A766D, 0x9C978D), hair = pair(0xE7E3DA, 0x33302B), deep = pair(0x2B6485, 0x7DB9DC), wash = pair(0xEDEAE2, 0x2E2B27), flare = pair(0xD0480F, 0xFF7F4C)
    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .regular, design: .serif) }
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
        c.label.font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 13).frame(height: 30)
            .foregroundStyle(filled ? Look.page : tint).background(filled ? tint : Look.wash, in: Capsule())
            .opacity(c.isPressed ? 0.7 : 1).contentShape(Capsule())
    }
}

/// A small fact under the title: the date, the folder, who finished it.
struct Chip: View {
    let icon: String, text: String
    var body: some View {
        HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 10.5)); Text(text).lineLimit(1) }
            .font(.system(size: 12)).foregroundStyle(Look.soft).padding(.horizontal, 10).frame(height: 26)
            .overlay(Capsule().strokeBorder(Look.hair)).fixedSize()
    }
}

/// The look of anything that floats over the page.
struct Floating: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(height: 46).background(Look.card, in: Capsule()).overlay(Capsule().strokeBorder(Look.hair)).shadow(color: .black.opacity(0.09), radius: 14, y: 5)
    }
}

/// Five bars that follow the voice while recording.
struct Bars: View {
    let levels: [Float], live: Bool
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<5, id: \.self) { i in
                let recent = levels.suffix(5), v = live && i < recent.count ? CGFloat(recent[recent.startIndex + i]).squareRoot() : [0.25, 0.55, 0.9, 0.5, 0.3][i]
                Capsule().frame(width: 2.5, height: max(3, min(16, v * 18)))
            }
        }.frame(height: 18).animation(.snappy, value: levels.count).accessibilityHidden(true)
    }
}
