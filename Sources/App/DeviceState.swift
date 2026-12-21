import Foundation
import UIKit
import Combine
import WatchConnectivity
import Darwin

enum PairState: Equatable {
    case checking, paired, unpaired, unavailable
}

/// Keep a single instance for the app. WCSession.default has only one delegate.
final class DeviceState: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var status: PairState = .checking
    @Published private(set) var note = "正在读取系统配对状态…"
    let phone: String
    let ios: String

    private var timeout: DispatchWorkItem?
    private var activationPending = false

    override init() {
        phone = Self.modelName()
        let version = ProcessInfo.processInfo.operatingSystemVersion
        ios = "\(version.majorVersion).\(version.minorVersion)" +
            (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
        super.init()
    }

    /// Called by SwiftUI on appearance, foregrounding and manual refresh.
    func refresh() {
        dispatchPrecondition(condition: .onQueue(.main))
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        finish(.unavailable, "请在真实 iPhone 上查看配对状态。")
        #else
        guard WCSession.isSupported() else {
            finish(.unavailable, "这台设备不支持查询 Apple Watch 配对状态。")
            return
        }
        let session = WCSession.default
        if session.delegate !== self { session.delegate = self }
        readState(session, mayActivate: true)
        #endif
    }

    /// Re-read the live session on the main queue. An asynchronous callback
    /// may refer to a watch that is no longer the current one.
    private func readState(_ session: WCSession, mayActivate: Bool, failed: Bool = false) {
        guard session.delegate === self else { return }
        switch session.activationState {
        case .activated:
            let paired = session.isPaired
            guard session.activationState == .activated else {
                waitForSession("正在切换手表，请稍候…")
                return
            }
            if paired {
                finish(.paired, "此 iPhone 已配对 Apple Watch，未检测手表是否在线。")
            } else {
                finish(.unpaired, "此 iPhone 尚未配对 Apple Watch。")
            }
        case .inactive:
            // Wait for sessionDidDeactivate before activating another session.
            waitForSession("正在切换手表，请稍候…")
        case .notActivated:
            if failed {
                finish(.unavailable, "系统暂时无法读取配对状态，请稍后刷新。")
            } else if mayActivate && !activationPending {
                activationPending = true
                waitForSession("正在读取系统配对状态…")
                session.activate()
            } else if !activationPending {
                finish(.unavailable, "系统配对状态暂不可用，请刷新。")
            }
        @unknown default:
            finish(.unavailable, "当前系统暂不支持查询配对状态。")
        }
    }

    private func waitForSession(_ message: String) {
        status = .checking
        note = message
        guard timeout == nil else { return }
        let timer = DispatchWorkItem { [weak self] in
            self?.finish(.unavailable, "读取配对状态超时，请稍后刷新。")
        }
        timeout = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timer)
    }

    private func finish(_ state: PairState, _ message: String) {
        timeout?.cancel()
        timeout = nil
        activationPending = false
        status = state
        note = message
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        let failed = error != nil || activationState != .activated
        DispatchQueue.main.async { [weak self] in
            self?.readState(session, mayActivate: false, failed: failed)
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in
            self?.readState(session, mayActivate: false)
        }
    }

    func sessionDidDeactivate(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in
            guard let self, session.delegate === self else { return }
            self.activationPending = false
            self.timeout?.cancel()
            self.timeout = nil
            self.readState(session, mayActivate: true)
        }
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in
            self?.readState(session, mayActivate: false)
        }
    }

    // Hardware identifiers for iPhones that support iOS 16 or newer.
    // Keep one row per marketed model so the manual picker has no duplicates.
    private static let models: [(name: String, identifiers: [String])] = [
        ("iPhone Duo", ["iPhone19,4"]),
        ("iPhone 18 Pro Max", ["iPhone19,3", "iPhone19,7"]),
        ("iPhone 18 Pro", ["iPhone19,2"]),
        ("iPhone 17e", ["iPhone18,5"]),
        ("iPhone 17 Pro Max", ["iPhone18,2"]),
        ("iPhone 17 Pro", ["iPhone18,1"]),
        ("iPhone 17", ["iPhone18,3"]),
        ("iPhone Air", ["iPhone18,4"]),
        ("iPhone 16e", ["iPhone17,5"]),
        ("iPhone 16 Pro Max", ["iPhone17,2"]),
        ("iPhone 16 Pro", ["iPhone17,1"]),
        ("iPhone 16 Plus", ["iPhone17,4"]),
        ("iPhone 16", ["iPhone17,3"]),
        ("iPhone 15 Pro Max", ["iPhone16,2"]),
        ("iPhone 15 Pro", ["iPhone16,1"]),
        ("iPhone 15 Plus", ["iPhone15,5"]),
        ("iPhone 15", ["iPhone15,4"]),
        ("iPhone 14 Pro Max", ["iPhone15,3"]),
        ("iPhone 14 Pro", ["iPhone15,2"]),
        ("iPhone 14 Plus", ["iPhone14,8"]),
        ("iPhone 14", ["iPhone14,7"]),
        ("iPhone SE (第 3 代)", ["iPhone14,6"]),
        ("iPhone 13 Pro Max", ["iPhone14,3"]),
        ("iPhone 13 Pro", ["iPhone14,2"]),
        ("iPhone 13", ["iPhone14,5"]),
        ("iPhone 13 mini", ["iPhone14,4"]),
        ("iPhone 12 Pro Max", ["iPhone13,4"]),
        ("iPhone 12 Pro", ["iPhone13,3"]),
        ("iPhone 12", ["iPhone13,2"]),
        ("iPhone 12 mini", ["iPhone13,1"]),
        ("iPhone SE (第 2 代)", ["iPhone12,8"]),
        ("iPhone 11 Pro Max", ["iPhone12,5"]),
        ("iPhone 11 Pro", ["iPhone12,3"]),
        ("iPhone 11", ["iPhone12,1"]),
        ("iPhone XR", ["iPhone11,8"]),
        ("iPhone XS Max", ["iPhone11,4", "iPhone11,6"]),
        ("iPhone XS", ["iPhone11,2"]),
        ("iPhone X", ["iPhone10,3", "iPhone10,6"]),
        ("iPhone 8 Plus", ["iPhone10,2", "iPhone10,5"]),
        ("iPhone 8", ["iPhone10,1", "iPhone10,4"])
    ]

    static let phoneChoices: [String] = models.map { $0.name }

    private static func modelName() -> String {
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        return "未知"
        #else
        var info = utsname()
        guard uname(&info) == 0 else { return "未知" }
        let machine = withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return models.first { $0.identifiers.contains(machine) }?.name ?? "未知"
        #endif
    }
}
