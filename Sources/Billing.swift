import Foundation

enum BillingKind: String, CaseIterable, Identifiable {
    case transfer = "转账"
    case redPacket = "红包"
    case payment = "微信支付"

    var id: String { rawValue }
}

enum BillingDirection {
    case incoming, outgoing, unknown
}

struct BillingRecord: Identifiable, Hashable {
    let id = UUID()
    let chatID: String
    let chatName: String
    let kind: BillingKind
    let statusLabel: String      // e.g. "已收款" / "发起转账" / blessing text / merchant title
    let amountText: String?      // raw formatted amount, nil when unknown (red packet)
    let amount: Double?
    let direction: BillingDirection
    let counterpart: String      // sender display name of the message
    let memo: String
    let time: Date
    let isSelf: Bool
}

/// Recovers billing-relevant events from the `[转账]` / `[红包]` / `[微信支付]` tags that
/// MessageCleaner (WeChatParser.swift) already produces for cleaned message text. This is
/// read off the same text the UI/LLM pipeline sees — no separate parse of the raw DB.
enum BillingEngine {
    static func parse(_ msgs: [Msg], chat: ChatItem) -> [BillingRecord] {
        var out: [BillingRecord] = []
        for m in msgs {
            if let r = parseTransfer(m, chat: chat) { out.append(r) }
            else if let r = parseRedPacket(m, chat: chat) { out.append(r) }
            else if let r = parsePayment(m, chat: chat) { out.append(r) }
        }
        return out
    }

    static func scan(chats: [ChatItem], since: Date?, until: Date?,
                     onProgress: (@Sendable (String) -> Void)? = nil) -> [BillingRecord] {
        var out: [BillingRecord] = []
        for chat in chats {
            onProgress?("扫描：\(chat.name)…")
            guard let msgs = try? ChatRepo.messages(for: chat, since: since, until: until, forLLM: false, cacheLoaded: true) else { continue }
            out.append(contentsOf: parse(msgs, chat: chat))
        }
        return out.sorted { $0.time > $1.time }
    }

    private static func parseTransfer(_ m: Msg, chat: ChatItem) -> BillingRecord? {
        let prefix = "[转账] "
        guard m.text.hasPrefix(prefix) else { return nil }
        var rest = String(m.text.dropFirst(prefix.count))
        var memo = ""
        if let memoRange = rest.range(of: " 备注：") {
            memo = String(rest[memoRange.upperBound...])
            rest = String(rest[..<memoRange.lowerBound])
        }
        let parts = rest.split(separator: " ", maxSplits: 1)
        let statusWord = String(parts.first ?? "")
        let amountText = parts.count > 1 ? String(parts[1]) : nil

        let direction: BillingDirection
        switch statusWord {
        case "发起转账": direction = m.isSelf ? .outgoing : .incoming
        case "已收款": direction = m.isSelf ? .incoming : .outgoing
        case "已退还": direction = m.isSelf ? .outgoing : .incoming
        default: direction = .unknown
        }

        return BillingRecord(
            chatID: chat.id, chatName: chat.name, kind: .transfer,
            statusLabel: statusWord, amountText: amountText,
            amount: amountText.flatMap(parseAmount),
            direction: direction, counterpart: m.sender, memo: memo,
            time: m.time, isSelf: m.isSelf
        )
    }

    private static func parseRedPacket(_ m: Msg, chat: ChatItem) -> BillingRecord? {
        let prefix = "[红包] "
        let suffix = "（具体金额不可见）"
        guard m.text.hasPrefix(prefix), m.text.hasSuffix(suffix) else { return nil }
        let inner = m.text.dropFirst(prefix.count).dropLast(suffix.count)
        return BillingRecord(
            chatID: chat.id, chatName: chat.name, kind: .redPacket,
            statusLabel: String(inner), amountText: nil, amount: nil,
            direction: m.isSelf ? .outgoing : .unknown,
            counterpart: m.sender, memo: "", time: m.time, isSelf: m.isSelf
        )
    }

    private static func parsePayment(_ m: Msg, chat: ChatItem) -> BillingRecord? {
        let prefix = "[微信支付] "
        guard m.text.hasPrefix(prefix), let sep = m.text.range(of: " 金额：") else { return nil }
        let titleStart = m.text.index(m.text.startIndex, offsetBy: prefix.count)
        let title = String(m.text[titleStart..<sep.lowerBound])
        let amountText = String(m.text[sep.upperBound...])
        return BillingRecord(
            chatID: chat.id, chatName: chat.name, kind: .payment,
            statusLabel: title, amountText: amountText,
            amount: parseAmount(amountText),
            direction: .unknown, counterpart: m.sender, memo: "",
            time: m.time, isSelf: m.isSelf
        )
    }

    private static func parseAmount(_ s: String) -> Double? {
        let cleaned = s
            .replacingOccurrences(of: "¥", with: "")
            .replacingOccurrences(of: "￥", with: "")
            .replacingOccurrences(of: "元", with: "")
            .trimmingCharacters(in: .whitespaces)
        return Double(cleaned)
    }
}
