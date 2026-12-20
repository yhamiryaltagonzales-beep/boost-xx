import SwiftUI

enum T {
    static let bg = Color(red: 0.016, green: 0.024, blue: 0.04)
    static let panel = Color(red: 0.055, green: 0.075, blue: 0.105)
    static let panel2 = Color(red: 0.085, green: 0.11, blue: 0.16)
    static let blue = Color(red: 0.12, green: 0.55, blue: 1.0)
    static let dim = Color.white.opacity(0.55)
    static let line = Color.white.opacity(0.07)
}

struct Card<Content: View>: View {
    let title: String?
    let content: Content
    init(_ title: String? = nil, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let t = title { Text(t.uppercased()).font(.system(size: 10, weight: .semibold)).kerning(1.2).foregroundColor(T.dim) }
            content
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(T.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.line, lineWidth: 1))
    }
}

struct GaugeRing: View {
    let value: Double; let title: String; let text: String
    var color: Color = T.blue
    var size: CGFloat = 112
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 8)
            Circle().trim(from: 0, to: CGFloat(min(max(value, 0), 1)))
                .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90)).shadow(color: color.opacity(0.6), radius: 6)
                .animation(.easeOut(duration: 0.6), value: value)
            VStack(spacing: 2) {
                Text(text).font(.system(size: size * 0.2, weight: .semibold, design: .rounded)).monospacedDigit().foregroundColor(.white)
                Text(title).font(.system(size: 9, weight: .medium)).kerning(1).foregroundColor(T.dim)
            }
        }.frame(width: size, height: size)
    }
}

struct Sparkline: View {
    let values: [Double]
    var maxValue: Double? = nil
    var color: Color = T.blue
    var body: some View {
        GeometryReader { g in
            let mx = Swift.max(maxValue ?? (values.max() ?? 1), 0.0001)
            ZStack {
                Path { p in
                    guard values.count > 1 else { return }
                    p.move(to: CGPoint(x: 0, y: g.size.height))
                    for (i, v) in values.enumerated() {
                        p.addLine(to: CGPoint(x: g.size.width * CGFloat(i) / CGFloat(values.count - 1), y: g.size.height * (1 - CGFloat(min(v / mx, 1)))))
                    }
                    p.addLine(to: CGPoint(x: g.size.width, y: g.size.height)); p.closeSubpath()
                }.fill(LinearGradient(colors: [color.opacity(0.25), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { p in
                    for (i, v) in values.enumerated() {
                        let pt = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(Swift.max(values.count - 1, 1)), y: g.size.height * (1 - CGFloat(min(v / mx, 1))))
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }.stroke(color, lineWidth: 1.5)
            }
        }
    }
}

struct BoostButtonStyle: ButtonStyle {
    var on: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .bold)).foregroundColor(.white)
            .padding(.horizontal, 44).padding(.vertical, 18)
            .background(Capsule().fill(on ? Color.green.opacity(0.75) : T.blue))
            .shadow(color: (on ? Color.green : T.blue).opacity(0.6), radius: configuration.isPressed ? 6 : 18)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct SoftButtonStyle: ButtonStyle {
    var tint: Color = T.blue
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9).fill(tint.opacity(configuration.isPressed ? 0.5 : 0.3)))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(tint.opacity(0.6), lineWidth: 1))
    }
}

struct Row: View {
    let a: String; let b: String
    var body: some View { HStack { Text(a).foregroundColor(T.dim); Spacer(); Text(b).monospacedDigit() }.font(.system(size: 12)) }
}

struct Banner: View {
    let text: String; var color: Color = .orange
    var body: some View {
        HStack(spacing: 8) { Image(systemName: "exclamationmark.triangle.fill"); Text(text).font(.system(size: 12)) }
            .foregroundColor(color).padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.12)))
    }
}

func fmtGB(_ v: Double) -> String { String(format: "%.1f GB", v) }
func pctText(_ v: Double) -> String { "\(Int(v.rounded()))%" }
func heat(_ v: Double, warn: Double = 70, bad: Double = 88) -> Color { v >= bad ? .red : (v >= warn ? .orange : T.blue) }
