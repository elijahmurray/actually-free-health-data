import SwiftUI

enum Brand {
    static let name = "Actually Free Health Data"
    static let shortName = "Actually Free Health Data"
    static let accent = Color("AccentColor")
    static let coral = Color(red: 1.0, green: 0.36, blue: 0.36)
    static let orange = Color(red: 1.0, green: 0.60, blue: 0.30)
    static let gradient = LinearGradient(colors: [coral, orange], startPoint: .topLeading, endPoint: .bottomTrailing)

    static let promise = "Your health data is yours. Free forever. Tip if it helped."
    static let manifesto = """
    I couldn't believe there was no free way to get my own Apple Health data out. Every exporter wanted a \
    subscription to hand me back my own heart rate. So I built one. It's free. It will always be free. I will \
    never charge you for your own data. Tips welcome. It's open source, so go make it better.
    """
    static let signature = "— Elijah"
}

/// The little logo mark: a heart making a break for it.
struct BrandMark: View {
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Brand.gradient)
            Image(systemName: "heart.fill")
                .font(.system(size: size * 0.5, weight: .bold))
                .foregroundStyle(.white)
            Image(systemName: "arrow.up.right")
                .font(.system(size: size * 0.2, weight: .heavy))
                .foregroundStyle(Brand.coral)
                .offset(x: size * 0.01, y: -size * 0.02)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StatusDot: View {
    var ok: Bool?
    var body: some View {
        Circle()
            .fill(ok == nil ? Color.secondary.opacity(0.4) : (ok! ? Color.green : Color.red))
            .frame(width: 9, height: 9)
    }
}

extension Date {
    var relative: String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        if abs(timeIntervalSinceNow) < 60 { return "just now" }
        return f.localizedString(for: self, relativeTo: Date())
    }
}
