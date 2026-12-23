# WatchPairing

从 [huami1314/Facet](https://github.com/huami1314/Facet) 单独提取的「手表跨版配对」功能，独立 iOS App，通过 GitHub Actions 云端构建，无需本地 Mac。

## 功能

- 向上兼容：提高 `maxPairingCompatibilityVersion`（默认目标 36，可选 28–99），让旧 iOS 配对更新版本 watchOS 的 Apple Watch
- 向下兼容：将 `minPairingCompatibilityVersion`、`minPairingCompatibilityVersionWithChipID` 设为 1，清空 `IOS_PAIRING_EOL_MIN_PAIRING_COMPATIBILITY_VERSION_CHIPIDS` 黑名单，并写入 `lastRestoreIdentifier_state = 0`（与 JiTou 鸡头模板一致）；应用后需关机重启手机，重启后再打开 Watch App 配对
- 写入域：`/private/var/mobile/Library/Preferences/com.apple.NanoRegistry.plist`
- NanoRegistry 为整文件模板写入（与鸡头一致，残留键随覆盖清除），覆盖前整文件备份原始文件，支持一键还原

## 构建产物

推送代码或手动触发 workflow 后，在 Actions 的 Artifacts 里下载：

| 文件 | 说明 |
|---|---|
| `WatchPairing.tipa` | TrollStore 版（no-sandbox，直接读写系统文件，最简单） |
| `WatchPairing-unsigned.ipa` | 未签名 IPA，留给 Sideloadly / AltStore / SideStore / 自己签名 |
| `WatchPairing-signed.ipa` | 仅当仓库配置了签名 secrets 时生成 |

## 签名（可选）

仓库 Secrets 里配置以下三项后，workflow 会自动生成已签名 IPA：

| Secret | 内容 |
|---|---|
| `P12_BASE64` | `.p12` 证书文件 base64（`base64 -i cert.p12 \| pbcopy`） |
| `P12_PASSWORD` | p12 密码 |
| `PROVISION_BASE64` | `.mobileprovision` 描述文件 base64 |

**Bundle ID 必须与描述文件的 `application-identifier` 一致**，默认配置为：

```
PRODUCT_BUNDLE_IDENTIFIER = app.JlDeazEvFo.25730
```

对应描述文件 `application-identifier = 949FAVCF87.app.JlDeazEvFo.25730`。换成你自己的证书时，修改 `project.yml` 和 `.github/workflows/build.yml` 里的 `BUNDLE_ID`（目前 workflow 里只用于说明，以 project.yml 为准）。

## 卡密验证

首次打开需要验证卡密，接口：

```
GET https://aa.jm2.top/api.php?api=kmlogon&app=10008&kami=<卡密>&markcode=<机器码>
```

- markcode 取 UIDevice.identifierForVendor（重启前稳定，重装 App 可能变化）
- 返回 JSON，code == 200 判定为验证通过，其他 code 显示服务端 msg
- 验证通过后卡密保存在本机 UserDefaults，下次启动自动重验
- 机器码可在验证页点按复制

## 用法

1. 安装后打开 App
2. 按需打开「当前系统配对更高版本 watchOS 新表」和/或「配对停更 / 老款 Apple Watch」
3. 点右上角「应用」，看到绿色状态卡
4. 划掉重开 Watch App 再配对；若仍拦截，重启一次 iPhone

## 来源与许可

核心逻辑（`Sources/Access/Hotd0gShim.*`、`Sources/Core/Hotd0g.swift`、`Sources/Core/PlistStore.swift`、`Sources/Core/StoredFile.swift`、`Sources/App/WatchPairingView.swift` 中的模型与界面）来自 huami1314/Facet，GPL-3.0，详见 `LICENSE`。
