import SwiftUI

struct PairBanner: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dynamicTypeSize) private var typeSize

    private var statusLabel: String {
        switch device.status {
        case .checking: return "正在检查"
        case .paired: return "已配对"
        case .unpaired: return "尚未配对"
        case .unavailable: return "状态未知"
        }
    }

    private var light: Color {
        switch device.status {
        case .paired: return Color(red: 0.34, green: 1, blue: 0.80)
        case .checking: return .white
        case .unpaired, .unavailable: return Color(red: 0.55, green: 0.88, blue: 1)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Circle().fill(light).frame(width: 7, height: 7)
                    Text("本机配对状态").font(.subheadline.weight(.medium))
                }.foregroundStyle(.white.opacity(0.87))
                Text(statusLabel).font(.system(.largeTitle, design: .rounded).weight(.bold)).minimumScaleFactor(0.84)
                Text(device.note).font(.footnote).foregroundStyle(.white.opacity(0.87))
                    .fixedSize(horizontal: false, vertical: true).lineSpacing(2)
            }
            Spacer(minLength: 0)
            if typeSize < .accessibility1 {
                WatchArt().frame(width: 98, height: 133).accessibilityHidden(true)
            }
        }
        .padding(21)
        .frame(minHeight: 176)
        .foregroundStyle(.white)
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.045, green: 0.13, blue: 0.32), Color(red: 0.10, green: 0.31, blue: 0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color.cyan.opacity(0.55), Color.clear], center: UnitPoint(x: 1, y: 0.15), startRadius: 5, endRadius: 155)
                ForEach(0..<3) { i in
                    Circle().stroke(.white.opacity(0.10), lineWidth: 1)
                        .frame(width: 157 + CGFloat(i * 48), height: 157 + CGFloat(i * 48))
                }.offset(x: 109)
            }.allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct WatchArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [.cyan, .blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 55, height: 128)
            Capsule().fill(.white.opacity(0.86)).frame(width: 8, height: 18).offset(x: 41, y: -16)
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(LinearGradient(colors: [.white, Color(red: 0.50, green: 0.74, blue: 1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 82, height: 92)
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.02, green: 0.07, blue: 0.19))
                .frame(width: 74, height: 84)
            Circle().stroke(Color.cyan.opacity(0.17), lineWidth: 5).frame(width: 54)
            Circle().trim(from: 0.08, to: 0.77).stroke(.cyan, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .frame(width: 54).rotationEffect(.degrees(-103))
            Circle().trim(from: 0.1, to: 0.88).stroke(Color.mint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: 40).rotationEffect(.degrees(108))
            Image(systemName: "link").font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
        }
        .rotationEffect(.degrees(12)).shadow(color: .black.opacity(0.16), radius: 7, y: 6)
    }
}
