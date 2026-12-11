import SwiftUI

/// Transfer / red-packet / WeChat-Pay bill view, derived from the `[转账]` / `[红包]` /
/// `[微信支付]` tags MessageCleaner produces. See Billing.swift for the parsing + the
/// deliberate limits (red packet grab amounts are never in the chat DB; the same transfer's
/// "发起/收款/退还" steps are listed as separate events rather than netted into one total).
struct BillingPanelView: View {
    @EnvironmentObject var model: AppModel
    @State private var scopeAll = true
    @State private var rangeDays = 30
    @State private var scanning = false
    @State private var records: [BillingRecord] = []
    @State private var progress = ""
    @State private var errorText: String?
    @State private var kindFilter: BillingKind?

    private var targetChats: [ChatItem] {
        scopeAll ? model.chats.filter { !$0.hidden } : model.watchedChats
    }

    private var filteredRecords: [BillingRecord] {
        guard let kindFilter else { return records }
        return records.filter { $0.kind == kindFilter }
    }

    private var totals: [(kind: BillingKind, incoming: Double, outgoing: Double, count: Int)] {
        BillingKind.allCases.map { kind in
            let rs = records.filter { $0.kind == kind }
            let incoming = rs.filter { $0.direction == .incoming }.compactMap(\.amount).reduce(0, +)
            let outgoing = rs.filter { $0.direction == .outgoing }.compactMap(\.amount).reduce(0, +)
            return (kind, incoming, outgoing, rs.count)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                controlsCard

                if scanning {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(progress.isEmpty ? "正在扫描聊天记录…" : progress).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .rexCard()
                } else if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(WQTheme.coral).rexCard()
                } else if records.isEmpty {
                    emptyState
                } else {
                    totalsCard
                    filterBar
                    ForEach(filteredRecords) { r in
                        RexBillingRow(record: r)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
    }

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "banknote.fill").foregroundStyle(WQTheme.amber)
                Text("按聊天记录推算的转账/红包/微信支付账单，仅供核对参考")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Picker("范围", selection: $scopeAll) {
                Text("全部会话").tag(true)
                Text("仅重点关注 (\(model.watchedChats.count))").tag(false)
            }
            .pickerStyle(.segmented)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 8)], spacing: 8) {
                ForEach([7, 30, 90, 180, 0], id: \.self) { d in
                    let active = rangeDays == d
                    Button {
                        rangeDays = d
                    } label: {
                        Text(d == 0 ? "全部历史" : "\(d)天")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(active ? WQTheme.accent : WQTheme.surfaceMuted)
                            .foregroundStyle(active ? WQTheme.onAccent : .primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                Task { await scan() }
            } label: {
                HStack {
                    Image(systemName: "magnifyingglass")
                    Text(scanning ? "扫描中…" : "扫描账单")
                }
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(WQTheme.accent)
                .foregroundStyle(WQTheme.onAccent)
                .clipShape(Capsule())
            }
            .disabled(scanning || targetChats.isEmpty)
        }
        .rexCard()
    }

    private var totalsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("同一笔转账的「发起/收款/退还」可能被分别计入，用于核对明细而非精确对账")
                .font(.caption2)
                .foregroundStyle(.secondary)
            ForEach(totals, id: \.kind) { t in
                HStack {
                    RexBadge(text: t.kind.rawValue, color: WQTheme.accent)
                    Text("\(t.count) 条").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    if t.incoming > 0 {
                        Text("收 ¥\(String(format: "%.2f", t.incoming))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(WQTheme.emerald)
                    }
                    if t.outgoing > 0 {
                        Text("付 ¥\(String(format: "%.2f", t.outgoing))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(WQTheme.coral)
                    }
                }
            }
        }
        .rexCard()
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                filterChip(nil, label: "全部\(records.count)")
                ForEach(BillingKind.allCases) { kind in
                    filterChip(kind, label: "\(kind.rawValue) \(records.filter { $0.kind == kind }.count)")
                }
            }
        }
    }

    private func filterChip(_ kind: BillingKind?, label: String) -> some View {
        let active = (kindFilter == kind)
        return Button {
            kindFilter = kind
        } label: {
            Text(label)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? WQTheme.accent.opacity(0.22) : Color.primary.opacity(0.055))
                .foregroundStyle(active ? WQTheme.accent : .secondary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "banknote.fill")
                .font(.system(size: 34))
                .foregroundStyle(WQTheme.amber)
            Text("点「扫描账单」统计转账、红包与微信支付记录")
                .font(.headline)
            Text("转账能读到精确金额/状态/备注；红包只能看到发/收事件，具体抢到多少微信没有存在聊天记录里；商家/收款通知按关键词+金额best-effort 提取，可能有遗漏。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .rexCard()
    }

    private func scan() async {
        scanning = true
        errorText = nil
        let chats = targetChats
        let since = rangeDays > 0 ? Date().addingTimeInterval(-Double(rangeDays) * 86_400) : nil
        records = await Task.detached(priority: .userInitiated) {
            BillingEngine.scan(chats: chats, since: since, until: nil) { msg in
                Task { @MainActor in progress = msg }
            }
        }.value
        scanning = false
        progress = ""
    }
}

private struct RexBillingRow: View {
    let record: BillingRecord

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    private var directionColor: Color {
        switch record.direction {
        case .incoming: return WQTheme.emerald
        case .outgoing: return WQTheme.coral
        case .unknown: return .secondary
        }
    }

    private var iconName: String {
        switch record.kind {
        case .transfer: return "arrow.left.arrow.right.circle.fill"
        case .redPacket: return "gift.fill"
        case .payment: return "creditcard.fill"
        }
    }

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: iconName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(directionColor)
                .frame(width: 30, height: 30)
                .background(directionColor.opacity(0.14))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(record.statusLabel)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    RexBadge(text: record.chatName, color: .secondary)
                }
                HStack(spacing: 6) {
                    Text(record.counterpart)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if !record.memo.isEmpty {
                        Text("· \(record.memo)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                if let amountText = record.amountText {
                    Text(amountText)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(directionColor)
                } else {
                    Text("金额不可见")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(Self.fmt.string(from: record.time))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .rexCard(padding: 12, cornerRadius: 16)
    }
}
