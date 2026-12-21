import SwiftUI

struct PairingGuide: View {
    @SceneStorage("pairingGuide.checkedSteps") private var checkedSteps = 0

    private let steps = [
        (
            title: "准备两台设备",
            detail: "解锁 iPhone，打开蓝牙并连接网络。按住手表侧边按钮，看到 Apple 标志后松开。"
        ),
        (
            title: "在 iPhone 上开始配对",
            detail: "让手表靠近 iPhone，轻点弹窗中的“继续”。没有弹窗时，打开 Watch App，轻点“开始配对”或“所有 Apple Watch”里的“添加 Apple Watch”。"
        ),
        (
            title: "扫描手表上的动画",
            detail: "给自己设置时，选“为我自己设置”。让手表上的动画居中显示在取景框里，等待 iPhone 提示已配对。"
        ),
        (
            title: "完成设置并等待同步",
            detail: "按提示设为新手表或从备份恢复。手表显示表盘后就能使用了。让两台设备保持靠近，以便继续同步。"
        )
    ]

    private var completed: Int {
        steps.indices.filter { isChecked($0) }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                checklist
                troubleshooting
                supportLink("查看 Apple 配对图文教程", article: "109015")
                    .padding(.horizontal, 4)
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("配对指南")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Color.accentColor)
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("配对清单")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(completed) / \(steps.count)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("共 \(steps.count) 步，已勾选 \(completed) 步")
            }
            ProgressView(value: Double(completed), total: Double(steps.count))
                .padding(.vertical, 12)
                .accessibilityHidden(true)
            Text("在系统 Watch App 里配对。每做完一步，回到这里轻点该步骤打勾。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.bottom, 6)

            ForEach(steps.indices, id: \.self) { index in
                if index > 0 { Divider().padding(.leading, 42) }
                stepRow(index)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 20)
        .padding(.bottom, 6)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func isChecked(_ index: Int) -> Bool {
        checkedSteps & (1 << index) != 0
    }

    private func stepRow(_ index: Int) -> some View {
        let step = steps[index]
        let checked = isChecked(index)
        return Button {
            checkedSteps ^= 1 << index
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: checked ? "checkmark.circle.fill" : "\(index + 1).circle")
                    .font(.title2.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(minWidth: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(step.title)
                        .font(.headline)
                    Text(step.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("第 \(index + 1) 步，\(step.title)。\(step.detail)")
        .accessibilityValue(checked ? "已勾选" : "未勾选")
    }

    private var troubleshooting: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("遇到问题？")
                .font(.title3.bold())
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                topic("扫不到动画，如何手动配对？",
                      symbol: "viewfinder",
                      detail: "轻点 iPhone 取景框下方的“手动配对 Apple Watch”。按屏幕提示选择对应手表，并在 iPhone 上输入手表显示的配对码。若手表已显示日常表盘，先查看下方的换机说明。",
                      link: "查看手动配对说明", article: "109015")
                Divider()
                topic("系统提示需要更新",
                      symbol: "arrow.down.circle",
                      detail: "先在 iPhone 的“设置”→“通用”→“软件更新”里检查 iOS。如果手机无法升级到所需版本，需要换用兼容的 iPhone。\n\n若提示更新 watchOS，请让 iPhone 连上无线局域网。手表电量至少要有 50%，更新期间保持充电，两台设备靠近，不要重启。",
                      link: "了解如何更新手表", article: "108926")
                Divider()
                topic("手表已配对，想换新手机",
                      symbol: "iphone",
                      detail: "先保留旧 iPhone 和手表上的数据。备份旧 iPhone 时，手表也会一起备份。用电脑备份时请选择加密，以保留健康和健身数据。\n\n在新 iPhone 上恢复备份，戴好并解锁手表，按提示继续。若仍显示“开始配对”，先确认备份并查看转移说明。取消配对会抹掉手表内容。",
                      link: "将手表转移到新 iPhone", article: "104956")
                Divider()
                topic("出现“激活锁”",
                      symbol: "lock",
                      detail: "请在系统设置界面登录与这块手表关联的 Apple 账户。若是二手表，请原主人通过已配对的 iPhone 取消配对，或在“查找”中按 Apple 指引移除手表。单独抹掉手表不会解除激活锁。",
                      link: "了解 Apple Watch 激活锁", article: "102573")
            }
            .padding(.horizontal, 18)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func topic(_ title: String, symbol: String, detail: String,
                       link: String, article: String) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                Text(detail)
                    .font(.subheadline)
                    .lineSpacing(3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                supportLink(link, article: article)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 6)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 54)
            .padding(.vertical, 3)
        }
    }

    @ViewBuilder
    private func supportLink(_ title: String, article: String) -> some View {
        if let url = URL(string: "https://support.apple.com/zh-cn/\(article)") {
            Link(destination: url) {
                HStack(spacing: 6) {
                    Text(title)
                    Image(systemName: "arrow.up.right")
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
            }
            .accessibilityHint("在浏览器中打开 Apple 支持页面")
        }
    }
}
