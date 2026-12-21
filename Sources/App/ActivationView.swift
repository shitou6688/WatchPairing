import SwiftUI

/// 卡密验证界面（沿用 PairPilot 卡片风格）
struct ActivationView: View {
    @ObservedObject var model: LicenseModel
    @FocusState private var focused: Bool
    @State private var copied = false

    private var errorText: String? {
        if case .locked(let msg) = model.state, let msg, !msg.isEmpty { return msg }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    hero

                    VStack(alignment: .leading, spacing: 10) {
                        Text("卡密验证").font(.headline).padding(.leading, 5)
                        VStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Image(systemName: "key.fill")
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 26)
                                TextField("请输入卡密", text: $model.kami)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textContentType(.oneTimeCode)
                                    .focused($focused)
                                    .submitLabel(.done)
                                    .onSubmit { Task { await model.verify(kami: model.kami) } }
                            }
                            .padding(.horizontal, 15).frame(minHeight: 56)

                            Divider().padding(.leading, 51)

                            Button {
                                UIPasteboard.general.string = model.machineCode
                                copied = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "iphone")
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(Color.accentColor)
                                        .frame(width: 26)
                                    Text("机器码").foregroundStyle(.secondary).font(.subheadline)
                                    Spacer(minLength: 2)
                                    Text(copied ? "已复制" : model.machineCode)
                                        .font(.footnote.monospaced())
                                        .foregroundStyle(copied ? Color.accentColor : Color.primary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Image(systemName: "doc.on.doc")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 15).frame(minHeight: 56)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .card()

                        if let errorText {
                            Text(errorText)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .padding(.horizontal, 6)
                        } else {
                            Text("卡密将与当前设备机器码绑定。首次验证通过后会自动记住卡密。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                        }
                    }

                    Button {
                        focused = false
                        Task { await model.verify(kami: model.kami) }
                    } label: {
                        HStack(spacing: 10) {
                            if model.busy {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "checkmark.seal.fill")
                            }
                            Text(model.busy ? "正在验证…" : "验证并进入")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                        .padding(.horizontal, 16).padding(.vertical, 14)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(.white)
                        .background(model.busy || model.kami.trimmingCharacters(in: .whitespaces).isEmpty
                                    ? Color.secondary.opacity(0.45) : Color.accentColor,
                                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.busy || model.kami.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("腕伴 · 卡密验证")
            .navigationBarTitleDisplayMode(.inline)
            .onTapGesture { focused = false }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Circle().fill(Color(red: 0.55, green: 0.88, blue: 1)).frame(width: 7, height: 7)
                Text("激活设备").font(.subheadline.weight(.medium))
            }
            .foregroundStyle(.white.opacity(0.87))

            Text("输入卡密").font(.system(.largeTitle, design: .rounded).weight(.bold))

            Text("验证通过后即可使用手表跨版本配对功能。")
                .font(.footnote).foregroundStyle(.white.opacity(0.87))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(21)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.045, green: 0.13, blue: 0.32),
                                        Color(red: 0.10, green: 0.31, blue: 0.75)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color.cyan.opacity(0.55), Color.clear],
                               center: UnitPoint(x: 1, y: 0.15), startRadius: 5, endRadius: 155)
            }.allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

private extension View {
    func card() -> some View {
        background(Color(uiColor: .secondarySystemGroupedBackground),
                   in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// 根视图：未激活时显示卡密验证，验证通过后进入手表配对主界面
struct RootGate: View {
    @StateObject private var license = LicenseModel()

    var body: some View {
        ZStack {
            switch license.state {
            case .unlocked:
                WatchPairingHome()
                    .transition(.opacity)
            case .checking:
                VStack(spacing: 14) {
                    ProgressView()
                    Text("正在验证卡密…").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemGroupedBackground))
            case .locked:
                ActivationView(model: license)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: license.state)
        .task { await license.verifySavedIfNeeded() }
    }
}
