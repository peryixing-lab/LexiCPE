//
//  GatewayError.swift
//  LexiCPE
//
//  Turns gateway error documents into readable, actionable messages so a failed
//  request never looks like an empty list.
//

import Foundation

struct GatewayError: Equatable, Identifiable {
    var code: String
    var title: String
    var detail: String
    var retryable: Bool
    var needsRelogin: Bool

    var id: String { code + "|" + title }

    static func named(_ code: String) -> GatewayError {
        switch code {
        case "125002":
            return GatewayError(code: code,
                                title: "会话已失效或接口受限",
                                detail: "网关拒绝了本次请求。重新获取通常可以恢复；若持续出现，请重新登录会话。",
                                retryable: true,
                                needsRelogin: true)
        case "125003":
            return GatewayError(code: code,
                                title: "会话令牌已失效",
                                detail: "一次性校验令牌过期，需要重新建立网关会话。",
                                retryable: true,
                                needsRelogin: true)
        case "108006":
            return GatewayError(code: code,
                                title: "密码错误",
                                detail: "网关拒绝了这个管理员密码，请确认后重试。",
                                retryable: false,
                                needsRelogin: false)
        case "108007":
            return GatewayError(code: code,
                                title: "错误次数超限，已被锁定",
                                detail: "网关暂时锁定登录，请等待锁定时间结束后再试。",
                                retryable: false,
                                needsRelogin: false)
        case "108003":
            return GatewayError(code: code,
                                title: "账号已在其他地方登录",
                                detail: "同一账号在另一台设备上建立了会话，需要重新登录。",
                                retryable: true,
                                needsRelogin: true)
        default:
            return GatewayError(code: code,
                                title: "网关返回错误 \(code)",
                                detail: "请求未被网关接受，可稍后重试。",
                                retryable: true,
                                needsRelogin: false)
        }
    }

    static func from(_ xml: CPEXML) -> GatewayError? {
        guard xml.isError else { return nil }
        let code = (xml.str("code") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            let excerpt = xml.raw
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
                .prefix(120)
            return GatewayError(code: "unknown",
                                title: "网关返回了错误响应",
                                detail: String(excerpt),
                                retryable: true,
                                needsRelogin: false)
        }
        var error = named(code)
        if let message = xml.str("message"), !message.isEmpty { error.detail = message }
        return error
    }

    static func network(_ reason: String) -> GatewayError {
        GatewayError(code: "network", title: "无法连接网关", detail: reason,
                     retryable: true, needsRelogin: false)
    }

    var summary: String { "\(title)（\(code)）" }
}
