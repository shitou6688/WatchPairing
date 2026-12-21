import SwiftUI

/// Thread-safe log collector used by the model while a write is in flight.
final class LineCollector {
    private let lock = NSLock()
    private var lines: [String] = []
    private let tag: String

    init(tag: String = "watch") {
        self.tag = tag
    }

    func add(_ line: String) {
        lock.lock(); lines.append(line); lock.unlock()
        FacetLog.shared.append("[\(tag)] \(line)")
    }

    var snapshot: [String] {
        lock.lock(); defer { lock.unlock() }
        return lines
    }
}

// MARK: - Model

@MainActor
final class WatchPairingModel: ObservableObject {
    static let maxVerKey = "maxPairingCompatibilityVersion"
    static let minVerKey = "minPairingCompatibilityVersion"
    static let minChipVerKey = "minPairingCompatibilityVersionWithChipID"
    static let minQuickSwitchKey = "minQuickSwitchCompatibilityVersion"
    static let eolChipIDsKey = "IOS_PAIRING_EOL_MIN_PAIRING_COMPATIBILITY_VERSION_CHIPIDS"

    @Published var unlockNewerWatchOS = false
    @Published var maxVersion: Int = 37
    @Published var unlockLegacyWatches = false

    @Published var activeMaxVersion: Int?
    @Published var activeMinVersion: Int?
    @Published var hasBackup = false
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var signingNote: String = ""
    @Published var loadFailed = false

    private var baselineNewer = false
    private var baselineMaxVer = 37
    private var baselineLegacy = false

    var isDirty: Bool {
        unlockNewerWatchOS != baselineNewer
            || (unlockNewerWatchOS && maxVersion != baselineMaxVer)
            || unlockLegacyWatches != baselineLegacy
    }

    var isOverrideActive: Bool {
        (activeMaxVersion ?? 0) > 27 || activeMinVersion == 1
    }

    func load() async {
        signingNote = Hotd0g.signingSummary()
        let store = PlistStore.shared
        let snap = await Task.detached { () -> (Int?, Int?, String?, Bool, Bool) in
            let dict = store.dictionary(for: .nanoRegistry)
            let maxV = (dict[Self.maxVerKey] as? NSNumber)?.intValue
            let minV = (dict[Self.minVerKey] as? NSNumber)?.intValue
            let chips = dict[Self.eolChipIDsKey] as? String
            let bak = store.hasBackup(.nanoRegistry)
            let mismatch = Hotd0g.bundleMismatch()
            return (maxV, minV, chips, bak, mismatch)
        }.value

        activeMaxVersion = snap.0
        activeMinVersion = snap.1
        hasBackup = snap.3
        loadFailed = snap.4

        let newerOn = (snap.0 ?? 0) > 27
        let legacyOn = (snap.1 == 1) || (snap.2 == "")
        unlockNewerWatchOS = newerOn
        maxVersion = newerOn ? (snap.0 ?? 37) : 37
        unlockLegacyWatches = legacyOn

        baselineNewer = unlockNewerWatchOS
        baselineMaxVer = maxVersion
        baselineLegacy = unlockLegacyWatches
    }

    func apply() async {
        guard !busy else { return }
        busy = true
        busyTitle = "正在应用修改…"
        log = []
        let collector = LineCollector(tag: "nanoregistry")
        let wantNewer = unlockNewerWatchOS
        let targetMax = maxVersion
        let wantLegacy = unlockLegacyWatches
        let store = PlistStore.shared

        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                var changes: [String: Any?] = [:]
                if wantNewer {
                    changes.updateValue(targetMax, forKey: Self.maxVerKey)
                } else {
                    changes.updateValue(nil, forKey: Self.maxVerKey)
                }

                if wantLegacy {
                    changes.updateValue(1, forKey: Self.minVerKey)
                    changes.updateValue(1, forKey: Self.minChipVerKey)
                    changes.updateValue(1, forKey: Self.minQuickSwitchKey)
                    changes.updateValue("", forKey: Self.eolChipIDsKey)
                } else {
                    changes.updateValue(nil, forKey: Self.minVerKey)
                    changes.updateValue(nil, forKey: Self.minChipVerKey)
                    changes.updateValue(nil, forKey: Self.minQuickSwitchKey)
                    changes.updateValue(nil, forKey: Self.eolChipIDsKey)
                }
                _ = try store.write(.nanoRegistry, changes: changes, log: { collector.add($0) })
                return .success(())
            } catch {
                collector.add("[Err] \(error.localizedDescription)")
                return .failure(error)
            }
        }.value

        busy = false
        log = collector.snapshot
        await load()
        switch result {
        case .success:
            alertMessage = "手表配对兼容表已更新。请先划掉重开 Watch App 尝试配对；若后台 nanoregistryd 自开机后已缓存旧表，重启一次手机即可。"
        case .failure(let error):
            alertMessage = "失败：" + error.localizedDescription
        }
    }

    func restoreOriginal() async {
        guard !busy else { return }
        busy = true
        busyTitle = "正在还原…"
        log = []
        let collector = LineCollector(tag: "nanoregistry")
        let store = PlistStore.shared
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                _ = try store.restore(.nanoRegistry, log: { collector.add($0) })
                return .success(())
            } catch {
                collector.add("[Err] \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        await load()
        switch result {
        case .success:
            alertMessage = "已还原原始手表配对设置；如后台 nanoregistryd 仍缓存旧兼容表，重启一次手机即可恢复。"
        case .failure(let error):
            alertMessage = "失败：" + error.localizedDescription
        }
    }
}

// MARK: - Root view (PairPilot visual language)

struct WatchPairingHome: View {
    @StateObject private var model = WatchPairingModel()
    @StateObject private var device = DeviceState()
    @Environment(\.scenePhase) private var phase
    @State private var confirmRestore = false
    @State private var showLog = false
    @State private var showAbout = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    PairBanner(device: device)

                    statusSection
                    newerSection
                    legacySection
                    actionsSection
                    if model.hasBackup { restoreSection }
                    if !model.log.isEmpty { logSection }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("腕伴 · 手表配对")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showAbout = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("使用说明")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { Task { await model.load() }; device.refresh() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("刷新")
                }
            }
            .refreshable {
                await model.load()
                await MainActor.run { device.refresh() }
            }
            .task { await model.load() }
            .onAppear { device.refresh() }
            .onChange(of: phase) { value in if value == .active { device.refresh() } }
            .alert("手表配对", isPresented: Binding(
                get: { model.alertMessage != nil },
                set: { if !$0 { model.alertMessage = nil } }
            )) {
                Button("好") { model.alertMessage = nil }
            } message: {
                Text(model.alertMessage ?? "")
            }
            .confirmationDialog("还原原始手表配对设置？", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("还原", role: .destructive) { Task { await model.restoreOriginal() } }
                Button("取消", role: .cancel) {}
            }
            .sheet(isPresented: $showAbout) {
                AboutSheet(signingNote: model.signingNote)
            }
            .sheet(isPresented: $showLog) {
                LogSheet(lines: model.log)
            }
        }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
    }

    // MARK: Sections

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("配对兼容状态").font(.headline).padding(.leading, 5)
            VStack(spacing: 0) {
                InfoRow(
                    icon: model.isOverrideActive ? "applewatch.radiowaves.left.and.right" : "applewatch",
                    tint: model.isOverrideActive ? .green : .secondary,
                    title: model.isOverrideActive ? "跨版本配对兼容已开启" : "原厂配对版本限制生效中",
                    value: model.isOverrideActive ? "已生效" : "受限制"
                )
                if let maxV = model.activeMaxVersion {
                    Divider().padding(.leading, 51)
                    InfoRow(icon: "arrow.up.circle", tint: .accentColor,
                            title: "最高兼容配对版本", value: "\(maxV)")
                }
                if let minV = model.activeMinVersion {
                    Divider().padding(.leading, 51)
                    InfoRow(icon: "arrow.down.circle", tint: .accentColor,
                            title: "最低兼容配对版本", value: "\(minV)")
                }
            }
            .card()
            Text(model.isOverrideActive
                 ? "已写入 NanoRegistry 配对兼容覆盖参数，重开 Watch App 后即可尝试配对。"
                 : "iOS 默认在配对时严格校验 watchOS 系统版本上下限。")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 6)
        }
    }

    private var newerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("向上兼容新系统手表").font(.headline).padding(.leading, 5)
            VStack(spacing: 0) {
                Toggle(isOn: $model.unlockNewerWatchOS) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("当前系统配对更高版本 watchOS 新表").font(.body.weight(.medium))
                        Text("提高 maxPairingCompatibilityVersion（iOS 27 默认上限为 27），无需升级 iPhone 系统即可配对搭载更新版 watchOS 的手表。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(15)

                if model.unlockNewerWatchOS {
                    Divider().padding(.leading, 51)
                    Stepper(value: $model.maxVersion, in: 28...99) {
                        HStack {
                            Text("目标最高兼容版本").foregroundStyle(.secondary).font(.subheadline)
                            Spacer(minLength: 2)
                            Text("\(model.maxVersion)")
                                .font(.body.weight(.medium).monospacedDigit())
                        }
                        .padding(.horizontal, 15).padding(.vertical, 12)
                    }
                }
            }
            .card()
        }
    }

    private var legacySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("向下兼容停更老表").font(.headline).padding(.leading, 5)
            VStack(spacing: 0) {
                Toggle(isOn: $model.unlockLegacyWatches) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("配对停更 / 老款 Apple Watch").font(.body.weight(.medium))
                        Text("将 minPairingCompatibilityVersion、minPairingCompatibilityVersionWithChipID、minQuickSwitchCompatibilityVersion 降为 1，并清空 EOL 芯片黑名单。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(15)
            }
            .card()
            Text("不会影响已配对手表的数据。点击「应用」后重开 Watch App 即可配对（若后台 nanoregistryd 自开机后已初始化过旧兼容表，重启一次手机即可）。注：跨越多代蓝牙同步协议大改时，个别新表盘或同步特性仍可能受限。")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 6)
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink {
                PairingGuide()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "list.number").font(.headline).foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("配对指南").font(.headline)
                        Text("开始配对、手动连接与常见问题").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 3)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .padding(16).card()
            }
            .buttonStyle(.plain)

            Button {
                Task { await model.apply() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                    Text(model.isDirty ? "应用修改" : "当前配置已应用")
                        .fontWeight(.semibold)
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .foregroundStyle(.white)
                .background(model.isDirty ? Color.accentColor : Color.secondary.opacity(0.45),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(model.busy || !model.isDirty)
            .accessibilityLabel("应用修改")

            if model.loadFailed {
                Text("当前签名与 Bundle ID 不一致，系统通道已拒绝。请用与描述文件 App ID 一致的 Bundle ID 重新签名。")
                    .font(.footnote).foregroundStyle(.red).padding(.horizontal, 6)
            }
        }
    }

    private var restoreSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("备份与还原").font(.headline).padding(.leading, 5)
            Button(role: .destructive) {
                confirmRestore = true
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.uturn.backward").font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("还原原始手表配对设置").font(.headline).foregroundStyle(.primary)
                        Text("恢复首次修改前备份的原始兼容参数").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 3)
                }
                .padding(16).card()
            }
            .buttonStyle(.plain)
            .disabled(model.busy)
        }
    }

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("运行日志").font(.headline).padding(.leading, 5)
                Spacer()
                Button("查看全部") { showLog = true }.font(.footnote)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(model.log.suffix(8).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(15)
            .card()
        }
    }
}

// MARK: - Small shared components

private struct InfoRow: View {
    let icon: String
    let tint: Color
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundStyle(tint)
                .frame(width: 26)
            Text(title).foregroundStyle(.secondary).font(.subheadline)
            Spacer(minLength: 2)
            Text(value).font(.body.weight(.medium)).multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 15).frame(minHeight: 56)
    }
}

struct PendingApplyBar: View {
    let isVisible: Bool
    let action: () -> Void

    var body: some View {
        if isVisible {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.tint)
                Text("有未应用的修改").font(.subheadline).lineLimit(2)
                Spacer(minLength: 4)
                Button(action: action) {
                    Text("应用").fontWeight(.semibold)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
    }
}

struct BusyOverlay: View {
    let title: String
    let log: [String]

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(title).font(.subheadline.weight(.medium))
                }
                if !log.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(log.enumerated()), id: \.offset) { _, line in
                                Text(line).font(.caption2.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 150)
                }
            }
            .padding(18)
            .frame(maxWidth: 300, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16)
        }
    }
}

private extension View {
    func card() -> some View {
        background(Color(uiColor: .secondarySystemGroupedBackground),
                   in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct AboutSheet: View {
    let signingNote: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("关于本工具") {
                    Text("本工具从 Facet 中单独提取了「手表跨版配对」功能，用于调整 iPhone 侧的 Apple Watch 配对兼容版本范围。")
                    Text("版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") · iOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
                }
                Section("签名状态") {
                    Text(signingNote).font(.caption.monospaced()).textSelection(.enabled)
                }
                Section("说明") {
                    Text("修改的是 com.apple.NanoRegistry.plist 中的配对兼容表；写入后需重开 Watch App，必要时重启一次 iPhone。实际配对仍可能受系统协议差异影响。")
                }
            }
            .navigationTitle("使用说明").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

private struct LogSheet: View {
    let lines: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(lines.isEmpty ? "暂无日志" : lines.joined(separator: "\n"))
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("运行日志").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
