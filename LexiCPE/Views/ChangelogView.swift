//
//  ChangelogView.swift
//  LexiCPE
//
//  Version history shown when tapping the version number in Settings.
//

import SwiftUI

struct ChangelogEntry: Identifiable {
    let id = UUID()
    let version: String
    let date: String
    let isCurrent: Bool
    let sections: [(title: String, items: [String], icon: String, tint: Color)]
}

enum Changelog {
    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
    static var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    static let all: [ChangelogEntry] = [
        ChangelogEntry(
            version: "1.4.0",
            date: "2026-11-09",
            isCurrent: true,
            sections: [
                ("纯原生网络层与登录修复", [
                    "完全移除隐藏 WebView，纯原生 URLSession + CryptoKit 完成 SCRAM-SHA256 握手与全量 API 请求",
                    "servernonce 与 CSRF 令牌统一使用 XML 解码后的值参与 HMAC（修复 &#x2F; 等实体未解码导致的 108006 失配）",
                    "单次 CSRF 令牌在 POST 间串行互斥，取到后立即消费，避免并发轮询触发 125003",
                    "本地密码迁移至 Application Support 0600 凭据文件，避免 ad-hoc 构建反复触发钥匙串弹窗"
                ], "checkmark.seal.fill", .statusGood),
                ("macOS 原生桌面重构", [
                    "采用侧边栏工作区、统一工具栏、浅/深色自适应主题与常驻菜单栏网速面板",
                    "拆分 1Hz 实时遥测与低频数据，窗口隐藏或失焦时自动降频以降低能耗",
                    "新增网关结构化错误提示、终端乱码修复与本机备注名、应用内更新 SHA256 校验"
                ], "macwindow", .accent)
            ]),
        ChangelogEntry(
            version: "1.3.3",
            date: "2026-11-09",
            isCurrent: false,
            sections: [
                ("历史记录：登录密码校验排查（已于 v1.4.0 修订）", [
                    "早期 WebView 阶段曾针对固件转义的 &#x2B; / &#x2F; 做过原始值兼容尝试",
                    "后续在纯原生重构中经真实网关验证，固件实际按 XML 解码后的文本比对 proof，已在 v1.4.0 统一修复并加入回归测试"
                ], "key.horizontal.fill", .statusWarn)
            ]),
        ChangelogEntry(
            version: "1.3.0",
            date: "2026-11-08",
            isCurrent: false,
            sections: [
                ("原生网络层（彻底修复 125003）", [
                    "不再依赖 WebView 内的 fetch 完成登录与数据请求",
                    "改用原生 URLSession，SessionID 通过 Cookie 请求头显式携带，完全绕开 WebKit 的 ITP 限制",
                    "SCRAM-SHA256 算法用 Swift 重写（含手写 PBKDF2），已与固件算法逐字节比对一致",
                    "WebView 仅用于获取初始会话 Cookie 与加载加密库"
                ], "bolt.horizontal.circle.fill", .statusGood)
            ]),
        ChangelogEntry(
            version: "1.2.0",
            date: "2026-11-08",
            isCurrent: false,
            sections: [
                ("125003 根因修复", [
                    "定位根因：WebKit 的 ITP 会隐藏 HttpOnly Cookie，导致 JS fetch 请求不带 SessionID，网关一律返回 125003",
                    "改为从原生层读取 SessionID，并显式通过 Cookie 请求头注入每次 fetch",
                    "已用真实网关验证：带 Cookie 后一次即可拿到 salt"
                ], "lock.shield.fill", .statusWarn),
                ("界面", [
                    "登录页底部显示版本号，可直接点开检查更新",
                    "发现新版本时在登录页显示绿点提示"
                ], "arrow.triangle.2.circlepath", .chartUp)
            ]),
        ChangelogEntry(
            version: "1.1.2",
            date: "2026-11-08",
            isCurrent: false,
            sections: [
                ("会话修复（125003）", [
                    "每次登录都重新加载网关页面，不再用 reload() 复用可能缺失 Cookie 的会话",
                    "登录前校验 SessionID Cookie 是否已下发，缺失则自动重试三次",
                    "页面打开时即预热隐藏 WebView（页面 + Cookie + forge.js），点登录即刻可用",
                    "会话无法建立时给出明确提示，而不是笼统的「握手失败」"
                ], "lock.shield.fill", .statusWarn)
            ]),
        ChangelogEntry(
            version: "1.1.1",
            date: "2026-11-08",
            isCurrent: false,
            sections: [
                ("登录握手修复", [
                    "修正请求顺序：先查登录状态，再取令牌并「立即」发起握手，中间不再插入其他请求",
                    "该固件会在任意请求后使令牌失效，这是上次报 125003 的原因",
                    "握手返回 125003 时自动刷新令牌重试一次",
                    "已用真实网关验证：一次即可拿到 salt 并完成登录"
                ], "bolt.fill", .statusWarn)
            ]),
        ChangelogEntry(
            version: "1.1.0",
            date: "2026-11-08",
            isCurrent: false,
            sections: [
                ("登录修复", [
                    "改用 callAsyncJavaScript 执行登录脚本（evaluateJavaScript 不支持 async/await，此前只会拿到 Promise 对象）",
                    "密码与用户名改为通过 arguments 传参，避免字符串拼进 JS 体导致的转义问题",
                    "等待页面内置的 forge.js 就绪后再发起握手，最多轮询 8 秒",
                    "密码错误时不再清空输入框，可直接重试"
                ], "key.fill", .statusWarn),
                ("界面修复", [
                    "密码框占位符改为「请输入管理密码」，不再与提示文字混淆",
                    "网关地址、用户名、密码统一为同一套输入组件",
                    "密码显隐按钮移入输入框内，修复点击区域"
                ], "paintbrush.fill", .chartUp),
                ("版本显示", [
                    "版本号改为读取构建设置（MARKETING_VERSION / CURRENT_PROJECT_VERSION）",
                    "修复此前 Info.plist 硬编码导致签名后始终显示 1.0 的问题",
                    "新增本更新日志页"
                ], "tag.fill", .statusGood)
            ]),
        ChangelogEntry(
            version: "1.0.1",
            date: "2026-11-08",
            isCurrent: false,
            sections: [
                ("登录架构", [
                    "隐藏 WKWebView 挂载到 window 后执行 JS（未挂载时 iOS 会暂停 JS 执行）",
                    "会话 Cookie 持久化，重启 App 后可复用",
                    "接口返回 125003 时自动重新登录并重试一次"
                ], "network", .accent),
                ("用户代理", [
                    "新增 Desktop UA（Mac Safari 17.4），获取 PC 版完整字段",
                    "设置页可切换电脑版 / 移动版"
                ], "safari.fill", .chartUp)
            ]),
        ChangelogEntry(
            version: "1.0.0",
            date: "2026-11-08",
            isCurrent: false,
            sections: [
                ("首次发布", [
                    "登录页：默认 192.168.8.1 / admin，支持记住密码与自动登录",
                    "首页：上下行速率每秒刷新、RSRP / SINR / RSRQ / RSSI、当前小区、流量统计",
                    "短信：收发件箱、未读标记、新建短信、详情查看",
                    "控制：移动数据 / 飞行 / 漫游 / WLAN 开关、重启设备、重启移动网络、恢复出厂",
                    "锁频：邻区扫描（按 SINR 着色排序）、频段锁定、PCI 锁定",
                    "参数：设备 / 网络 / 射频 / 终端四组，点按复制",
                    "设置：会话状态、密码、刷新频率、关于"
                ], "sparkles", .statusWarn),
                ("视觉", [
                    "动态极光背景",
                    "全局毛玻璃材质与渐变描边",
                    "胶囊式底部导航栏，选中项弹性滑动",
                    "玻璃质感 App 图标"
                ], "circle.hexagongrid.fill", .statusDanger)
            ])
    ]
}

// MARK: - View

struct ChangelogView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: true) {
                VStack(spacing: 14) {
                    header
                    ForEach(Changelog.all) { entry in
                        entryCard(entry)
                    }
                    Spacer(minLength: 20)
                }
                .padding(20)
            }
        }
        .frame(minWidth: 480, minHeight: 560)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("更新日志")
                    .font(.app(size: 20, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Text("当前版本 v\(Changelog.appVersion) (\(Changelog.buildNumber))")
                    .font(.app(size: 11))
                    .foregroundStyle(Color.textSecondary)
            }
            Spacer()
            MacIconButton(systemImage: "xmark", help: "关闭", size: 28) { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.bottom, 2)
    }

    private func entryCard(_ e: ChangelogEntry) -> some View {
        MacCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("v\(e.version)")
                        .font(.app(size: 16, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                    if e.isCurrent {
                        StatusPill(text: "当前", tint: .accent, soft: .accentSoft)
                    }
                    Spacer()
                    Text(e.date)
                        .font(.app(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color.textTertiary)
                }

                ForEach(Array(e.sections.enumerated()), id: \.offset) { _, sec in
                    sectionBlock(sec.title, items: sec.items, icon: sec.icon, tint: sec.tint)
                }
            }
        }
    }

    private func sectionBlock(_ title: String, items: [String],
                              icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.app(size: 10.5, weight: .bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.app(size: 11.5, weight: .bold))
                    .foregroundStyle(Color.textPrimary)
            }
            ForEach(Array(items.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .top, spacing: 7) {
                    Circle()
                        .fill(tint.opacity(0.75))
                        .frame(width: 4, height: 4)
                        .padding(.top, 5.5)
                    Text(line)
                        .font(.app(size: 11.5))
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.top, 2)
    }
}
