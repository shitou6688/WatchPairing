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

    private var baselineNewer = false
    private var baselineMaxVer = 37
    private var baselineLegacy = false

    var isDirty: Bool {
        unlockNewerWatchOS != baselineNewer
            || (unlockNewerWatchOS && maxVersion != baselineMaxVer)
            || unlockLegacyWatches != baselineLegacy
    }

    func load() async {
        let store = PlistStore.shared
        let snap = await Task.detached { () -> (Int?, Int?, String?, Bool) in
            let dict = store.dictionary(for: .nanoRegistry)
            let maxV = (dict[Self.maxVerKey] as? NSNumber)?.intValue
            let minV = (dict[Self.minVerKey] as? NSNumber)?.intValue
            let chips = dict[Self.eolChipIDsKey] as? String
            let bak = store.hasBackup(.nanoRegistry)
            return (maxV, minV, chips, bak)
        }.value

        activeMaxVersion = snap.0
        activeMinVersion = snap.1
        hasBackup = snap.3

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
        busyTitle = L("Applying changes…")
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
            alertMessage = L("Watch pairing compatibility updated. Force-quit and reopen the Watch app to pair; if nanoregistryd already cached the old table since boot, restart your iPhone once.")
        case .failure(let error):
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func restoreOriginal() async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Restoring…")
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
            alertMessage = L("Original Watch pairing settings restored. Restart your iPhone if nanoregistryd still holds the previous compatibility table in memory.")
        case .failure(let error):
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }
}

// MARK: - View

struct WatchPairingView: View {
    @StateObject private var model = WatchPairingModel()
    @State private var confirmRestore = false

    private var isOverrideActive: Bool {
        (model.activeMaxVersion ?? 0) > 27 || model.activeMinVersion == 1
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: isOverrideActive ? "applewatch.checkmark" : "applewatch")
                        .font(.title2)
                        .foregroundStyle(isOverrideActive ? Color.green : Color.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isOverrideActive
                             ? L("Cross-Version Pairing Active")
                             : L("Stock Pairing Limits Active"))
                            .font(.headline)
                        Text(isOverrideActive
                             ? L("NanoRegistry compatibility overrides are written on disk.")
                             : L("iOS enforces strict watchOS version matching during Watch pairing."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                if let maxV = model.activeMaxVersion {
                    LabeledContent(L("Max Compatibility Version"), value: "\(maxV)")
                }
                if let minV = model.activeMinVersion {
                    LabeledContent(L("Min Compatibility Version"), value: "\(minV)")
                }
            } header: {
                Text(L("Status"))
            }

            Section {
                Toggle(isOn: $model.unlockNewerWatchOS) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Pair newer watchOS on current iOS"))
                        Text(L("Raises maxPairingCompatibilityVersion (iOS 27 default is 27) so you can pair an Apple Watch running newer watchOS without updating your iPhone."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if model.unlockNewerWatchOS {
                    Stepper(value: $model.maxVersion, in: 28...99) {
                        HStack {
                            Text(L("Target Max Compatibility"))
                            Spacer()
                            Text("\(model.maxVersion)")
                                .font(.body.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(L("Newer watchOS"))
            }

            Section {
                Toggle(isOn: $model.unlockLegacyWatches) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Pair retired / older Apple Watch models"))
                        Text(L("Lowers minPairingCompatibilityVersion, minPairingCompatibilityVersionWithChipID, and minQuickSwitchCompatibilityVersion to 1 and clears the EOL chip-ID blocklist."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(L("Legacy Apple Watch"))
            } footer: {
                Text(L("Existing paired Watch data is preserved. Reopen the Watch app after tapping Apply (restart your iPhone once if nanoregistryd already cached the compatibility table since boot). Note: major protocol mismatches across very distant watchOS generations may still limit some newer watch faces or sync features."))
            }

            if model.hasBackup {
                Section {
                    Button(role: .destructive) {
                        confirmRestore = true
                    } label: {
                        Label(L("Restore original Watch pairing settings"), systemImage: "arrow.uturn.backward")
                    }
                    .disabled(model.busy)
                    .confirmationDialog(L("Restore original Watch pairing settings?"),
                                        isPresented: $confirmRestore,
                                        titleVisibility: .visible) {
                        Button(L("Restore"), role: .destructive) {
                            Task { await model.restoreOriginal() }
                        }
                        Button(L("Cancel"), role: .cancel) {}
                    }
                }
            }

            if !model.log.isEmpty {
                Section(L("Session Log")) {
                    ForEach(Array(model.log.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle(L("Watch Pairing"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(L("Apply")) {
                    Task { await model.apply() }
                }
                .fontWeight(.semibold)
                .disabled(model.busy || !model.isDirty)
            }
        }
        .task { await model.load() }
        .safeAreaInset(edge: .bottom) {
            PendingApplyBar(isVisible: model.isDirty && !model.busy) {
                Task { await model.apply() }
            }
        }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
        .alert("手表配对", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            Button(L("OK")) { model.alertMessage = nil }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }
}

// MARK: - Shared small views (extracted from Facet)

struct PendingApplyBar: View {
    let isVisible: Bool
    let action: () -> Void

    var body: some View {
        if isVisible {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.tint)
                Text(L("Pending changes — tap Apply to write"))
                    .font(.subheadline)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Button(action: action) {
                    Text(L("Apply"))
                        .fontWeight(.semibold)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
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
