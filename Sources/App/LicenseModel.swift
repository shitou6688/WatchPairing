import Foundation
import UIKit

/// 卡密验证状态
enum LicenseState: Equatable {
    case checking
    case locked(String?)
    case unlocked
}

/// 对接极简验证系统（aa.jm2.top）
/// GET https://aa.jm2.top/api.php?api=kmlogon&app=10008&kami=<卡密>&markcode=<机器码>
@MainActor
final class LicenseModel: ObservableObject {
    static let apiBase = "https://aa.jm2.top/api.php"
    static let appID = "10008"
    private static let keyDefaultsKey = "wp.kami.key.v1"

    @Published var state: LicenseState = .checking
    @Published var kami: String = ""
    @Published var busy = false
    @Published var message: String?

    let machineCode: String

    init() {
        machineCode = Self.machineCode()
        kami = UserDefaults.standard.string(forKey: Self.keyDefaultsKey) ?? ""
    }

    /// 机器码：优先使用 identifierForVendor，重启/重装前保持稳定
    static func machineCode() -> String {
        if let id = UIDevice.current.identifierForVendor?.uuidString {
            return id
        }
        let fallbackKey = "wp.kami.machine.v1"
        if let saved = UserDefaults.standard.string(forKey: fallbackKey) {
            return saved
        }
        let generated = UUID().uuidString
        UserDefaults.standard.set(generated, forKey: fallbackKey)
        return generated
    }

    func verifySavedIfNeeded() async {
        let saved = (UserDefaults.standard.string(forKey: Self.keyDefaultsKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !saved.isEmpty else {
            state = .locked(nil)
            return
        }
        kami = saved
        await verify(kami: saved)
    }

    @discardableResult
    func verify(kami raw: String) async -> Bool {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            state = .locked("请输入卡密")
            return false
        }
        guard !busy else { return false }
        busy = true
        message = nil
        state = .checking

        let (ok, msg) = await Self.request(key: key, machineCode: machineCode)
        busy = false
        if ok {
            UserDefaults.standard.set(key, forKey: Self.keyDefaultsKey)
            kami = key
            state = .unlocked
            return true
        } else {
            state = .locked(msg)
            return false
        }
    }

    private static func request(key: String, machineCode: String) async -> (Bool, String?) {
        var components = URLComponents(string: apiBase)
        components?.queryItems = [
            URLQueryItem(name: "api", value: "kmlogon"),
            URLQueryItem(name: "app", value: appID),
            URLQueryItem(name: "kami", value: key),
            URLQueryItem(name: "markcode", value: machineCode),
        ]
        guard let url = components?.url else { return (false, "接口地址无效") }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                return (false, "服务器错误（HTTP \(http.statusCode)）")
            }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return (false, "返回数据格式错误")
            }
            let code = (json["code"] as? Int) ?? Int((json["code"] as? String) ?? "")
            let msg = (json["msg"] as? String) ?? (json["message"] as? String)
            if code == 200 {
                return (true, msg)
            }
            return (false, msg?.isEmpty == false ? msg : "验证失败")
        } catch {
            return (false, "网络错误：\(error.localizedDescription)")
        }
    }
}
