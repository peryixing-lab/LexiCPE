//
//  SMSView.swift
//  LexiCPE
//
//  Mail-style SMS centre: segmented inbox/outbox, 300pt master list, reading pane,
//  and an explicit gateway-error state with retry / re-login.
//

import SwiftUI
import AppKit

struct SMSView: View {
    @EnvironmentObject var store: CPEStore
    @EnvironmentObject var nav: AppNavigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var box = 1
    @State private var messages: [CPESms] = []
    @State private var inboxCount: Int?
    @State private var outboxCount: Int?
    @State private var selectedID: String?
    @State private var query = ""
    @State private var loading = false
    @State private var paneState: PaneState = .loading
    @State private var showingCompose = false
    @State private var composePhone = ""
    @State private var copiedToast = false
    @State private var toast: String?

    private enum PaneState: Equatable {
        case loading, empty, ready
        case error(GatewayError)
    }

    private var filtered: [CPESms] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return messages }
        return messages.filter {
            $0.phone.localizedCaseInsensitiveContains(q)
                || $0.content.localizedCaseInsensitiveContains(q)
        }
    }

    private var selectedMessage: CPESms? {
        guard let selectedID else { return filtered.first }
        return filtered.first { $0.index == selectedID } ?? filtered.first
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            MacDivider()

            HStack(spacing: 0) {
                listPane
                    .frame(width: 300)
                Rectangle().fill(Color.borderSubtle).frame(width: 1)
                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.canvas)
        .macToast($toast)
        .task { await load() }
        .onChange(of: nav.refreshTick) { _ in
            Task { await load() }
        }
        .onChange(of: nav.composeSMSToken) { _ in
            composePhone = ""
            showingCompose = true
        }
        .sheet(isPresented: $showingCompose) {
            ComposeSMSView(initialPhone: composePhone) { phone, text in
                await send(phone: phone, text: text)
            }
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        let inboxTitle = inboxCount.map { "收件箱 (\($0))" } ?? "收件箱"
        let outboxTitle = outboxCount.map { "发件箱 (\($0))" } ?? "发件箱"
        return HStack(spacing: 10) {
            MacSegmented([
                (1, inboxTitle),
                (2, outboxTitle)
            ], selection: $box)
            .onChange(of: box) { _ in
                selectedID = nil
                Task { await load() }
            }

            if store.smsUnread > 0 {
                StatusPill(text: "未读 \(store.smsUnread)", tint: .accent, soft: .accentSoft)
            }

            MacSearchField(placeholder: "搜索号码或内容", text: $query, width: 200)

            Spacer(minLength: 8)

            MacButton(title: "新建短信", icon: "square.and.pencil", kind: .primary) {
                composePhone = ""
                showingCompose = true
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color.surface)
    }

    // MARK: Master

    private var listPane: some View {
        Group {
            if case .error(let error) = paneState {
                VStack(spacing: 10) {
                    ZStack {
                        Circle().fill(Color.statusWarnSoft).frame(width: 40, height: 40)
                        Image(systemName: "exclamationmark.circle")
                            .font(.app(size: 19, weight: .semibold))
                            .foregroundStyle(Color.statusWarn)
                    }
                    Text("无法读取网关短信")
                        .font(.app(size: 13, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                    Text("\(error.summary)：\(error.detail)")
                        .font(.app(size: 11.5))
                        .foregroundStyle(Color.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .padding(.horizontal, 16)
                    VStack(spacing: 8) {
                        MacButton(title: "重新获取", icon: "arrow.clockwise", kind: .primary) {
                            Task { await load() }
                        }
                        if error.needsRelogin {
                            MacButton(title: "重新登录会话", icon: "key", kind: .secondary) {
                                Task {
                                    await store.bridge.boot(force: true)
                                    await load()
                                }
                            }
                        }
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            } else if case .loading = paneState, messages.isEmpty {
                SkeletonList(rows: 7)
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else if filtered.isEmpty {
                StateView(kind: .empty,
                          icon: "tray",
                          title: query.isEmpty ? (box == 1 ? "收件箱为空" : "发件箱为空") : "未找到匹配的短信",
                          message: query.isEmpty ? nil : "换个号码或关键字试试")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, item in
                            SMSListRow(sms: item,
                                       selected: selectedMessage?.index == item.index) {
                                withAnimation(Motion.quick) {
                                    selectedID = item.index
                                    if let idx = messages.firstIndex(where: { $0.index == item.index }),
                                       messages[idx].unread {
                                        messages[idx].unread = false
                                        #if DEBUG
                                        if store.demoMode { store.smsUnread = max(0, store.smsUnread - 1) }
                                        #endif
                                    }
                                }
                            }
                            if index < filtered.count - 1 { MacDivider() }
                        }
                    }
                }
            }
        }
        .background(Color.canvas)
    }

    // MARK: Detail

    private var detailPane: some View {
        Group {
            if case .error = paneState {
                StateView(kind: .empty, icon: "envelope",
                          title: "等待恢复短信列表连接")
            } else if let sms = selectedMessage {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(Color.accentSoft).frame(width: 40, height: 40)
                            Image(systemName: "person.fill")
                                .font(.app(size: 15))
                                .foregroundStyle(Color.accent)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(sms.phone.isEmpty ? "未知号码" : sms.phone)
                                .font(.app(size: 15.5, weight: .semibold))
                                .foregroundStyle(Color.textPrimary)
                                .textSelection(.enabled)
                            Text("\(box == 1 ? "来自" : "发送至") · \(sms.date)")
                                .font(.app(size: 11.5))
                                .foregroundStyle(Color.textTertiary)
                        }

                        Spacer()

                        MacButton(title: copiedToast ? "已复制" : "复制内容",
                                  icon: copiedToast ? "checkmark" : "doc.on.doc",
                                  kind: .secondary) {
                            copyBody(sms.content)
                        }

                        if !sms.phone.isEmpty {
                            MacButton(title: "回复", icon: "arrowshape.turn.up.left.fill", kind: .primary) {
                                composePhone = sms.phone
                                showingCompose = true
                            }
                        }
                    }

                    MacDivider()

                    ScrollView {
                        Text(sms.content)
                            .font(.app(size: 13.5))
                            .lineSpacing(5)
                            .foregroundStyle(Color.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .padding(24)
                .id(sms.index)
                .transition(.opacity)
            } else {
                StateView(kind: .empty, icon: "envelope.open",
                          title: "从左侧列表选择一条短信查看详情")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.surface)
    }

    // MARK: Actions

    func load() async {
        loading = true
        paneState = .loading
        defer { loading = false }

        #if DEBUG
        if store.demoMode {
            let demo = DemoSupport.messages(inbox: box == 1)
            inboxCount = DemoSupport.messages(inbox: true).count
            outboxCount = DemoSupport.messages(inbox: false).count
            messages = demo
            paneState = demo.isEmpty ? .empty : .ready
            selectedID = demo.first?.index
            return
        }
        #endif

        let body = "<request><PageIndex>1</PageIndex><ReadCount>50</ReadCount><BoxType>\(box)</BoxType>"
            + "<SortType>0</SortType><Ascending>0</Ascending><UnreadPreferred>0</UnreadPreferred></request>"
        guard let response = await store.bridge.action("/api/sms/sms-list", body: body) else {
            messages = []
            let reason = store.bridge.lastActionFailure ?? "原因未知"
            paneState = .error(.network(reason))
            return
        }

        if let error = GatewayError.from(response) {
            messages = []
            paneState = .error(error)
            return
        }

        let parsed = parse(response.raw)
        messages = parsed
        if box == 1 { inboxCount = parsed.count } else { outboxCount = parsed.count }
        paneState = parsed.isEmpty ? .empty : .ready
        if selectedID == nil || !parsed.contains(where: { $0.index == selectedID }) {
            selectedID = parsed.first?.index
        }
        if box == 1 { await markReadIfNeeded(response.raw) }
    }

    private func parse(_ raw: String) -> [CPESms] {
        var out: [CPESms] = []
        for node in CPEXML(raw: raw, isError: false).children("Message") {
            let content = (node.str("Content") ?? "").replacingOccurrences(of: "\n", with: " ")
            out.append(CPESms(
                index: node.str("Index") ?? "",
                phone: node.str("Phone") ?? "",
                content: Self.decodeB64(content),
                date: Self.formatDate(node.str("Date") ?? ""),
                unread: node.str("Smstat") == "0",
                box: node.str("SmsType") == String(box) ? (box == 1 ? "inbox" : "outbox") : "inbox"
            ))
        }
        return out
    }

    static func decodeB64(_ s: String) -> String { SMSContent.decodeBase64(s) }

    static func formatDate(_ d: String) -> String {
        if d.contains("-") { return String(d.prefix(16)) }
        let parts = d.split(separator: ",")
        if parts.count >= 5 {
            return "20\(parts[0])-\(parts[1])-\(parts[2]) \(parts[3]):\(parts[4])"
        }
        return d
    }

    /// Only clear the unread state when the gateway actually accepted the update.
    private func markReadIfNeeded(_ raw: String) async {
        let indexes = CPEXML(raw: raw, isError: false).children("Message").compactMap { node -> String? in
            guard node.str("Smstat") == "0", let index = node.str("Index"), !index.isEmpty else { return nil }
            return index
        }
        guard !indexes.isEmpty else { return }
        let body = "<request>" + indexes.map { "<Index>\(CPEXML.escape($0))</Index>" }.joined() + "</request>"
        if let response = await store.bridge.action("/api/sms/set-read", body: body),
           !response.isError {
            let marked = Set(indexes)
            for i in messages.indices where marked.contains(messages[i].index) {
                messages[i].unread = false
            }
            if let count = try? await store.bridge.call("/api/sms/sms-count"),
               let unread = count.int("LocalUnread") {
                store.smsUnread = unread
            } else {
                store.smsUnread = max(0, store.smsUnread - indexes.count)
            }
        }
    }

    private func send(phone: String, text: String) async {
        #if DEBUG
        if store.demoMode {
            toast = "演示模式：已模拟发送短信"
            return
        }
        #endif
        let safePhone = CPEXML.escape(phone.trimmingCharacters(in: .whitespacesAndNewlines))
        let body = "<request><Index>-1</Index><Phones><Phone>\(safePhone)</Phone></Phones><Sca></Sca>"
            + "<Content>\(Data(text.utf8).base64EncodedString())</Content><Length>\(text.count)</Length>"
            + "<Reserved>1</Reserved><Date>-1</Date></request>"
        guard let response = await store.bridge.action("/api/sms/send-sms", body: body) else {
            toast = store.bridge.lastActionFailure ?? "短信发送失败"
            return
        }
        if response.isError {
            let error = GatewayError.from(response)
            toast = error?.summary ?? "短信发送失败"
        } else {
            toast = "短信已发送"
        }
        await load()
    }

    private func copyBody(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        toast = "已复制短信内容"
        withAnimation(Motion.quick) { copiedToast = true }
        Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            withAnimation(Motion.quick) { copiedToast = false }
        }
    }
}

// MARK: - Row

private struct SMSListRow: View {
    let sms: CPESms
    let selected: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if sms.unread {
                        Circle().fill(Color.accent).frame(width: 7, height: 7)
                    }
                    Text(sms.phone.isEmpty ? "未知号码" : sms.phone)
                        .font(.app(size: 13, weight: .semibold))
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Text(sms.date)
                        .font(.app(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color.textTertiary)
                        .monospacedDigit()
                }
                Text(sms.content.isEmpty ? "（无正文）" : sms.content)
                    .font(.app(size: 11.5))
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(2)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(selected ? Color.accentSoft : (hovered ? Color.hover : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(Motion.hover) { hovered = inside } }
    }
}

// MARK: - Compose

struct ComposeSMSView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var phone: String
    @State private var text = ""
    @State private var sending = false
    let onSend: (String, String) async -> Void

    init(initialPhone: String = "", onSend: @escaping (String, String) async -> Void) {
        _phone = State(initialValue: initialPhone)
        self.onSend = onSend
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("新建短信")
                    .font(.app(size: 16, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.app(size: 12))
                    .foregroundStyle(Color.textSecondary)
                    .keyboardShortcut(.cancelAction)
            }

            field("收件人号码") {
                TextField("", text: $phone,
                          prompt: Text("输入手机号码").foregroundColor(Color.textTertiary))
                    .textFieldStyle(.plain)
                    .font(.app(size: 13))
                    .foregroundStyle(Color.textPrimary)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("短信正文")
                        .font(.app(size: 11, weight: .medium))
                        .foregroundStyle(Color.textSecondary)
                    Spacer()
                    Text("\(text.count) 字")
                        .font(.app(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color.textTertiary)
                }
                TextEditor(text: $text)
                    .font(.app(size: 13))
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(Color.textPrimary)
                    .padding(8)
                    .frame(minHeight: 150)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.subtle))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.borderSubtle, lineWidth: 1))
            }

            HStack {
                Spacer()
                MacButton(title: sending ? "发送中…" : "发送短信", kind: .primary,
                          enabled: !phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !text.isEmpty && !sending) {
                    Task {
                        sending = true
                        await onSend(phone, text)
                        sending = false
                        dismiss()
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(Color.canvas)
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.app(size: 11, weight: .medium))
                .foregroundStyle(Color.textSecondary)
            content()
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.surface))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.borderStrong, lineWidth: 1))
        }
    }
}
