import QuotaBarCore
import SwiftUI

struct ProviderInsights: View {
    let store: AppStore
    let provider: Provider
    @ViewState private var weekly = false
    @ViewState private var plan = false
    @ViewState private var cost = ""
    @ViewState private var invalid = false
    @FocusState private var editingCost: Bool

    private var kind: WindowKind {
        provider.session == nil || (plan && provider.weekly != nil) ? .weekly : .session
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Alert at").fontWeight(.medium)
                ForEach([50, 20, 10], id: \.self) { level in
                    let selected = provider.thresholds.contains(level)
                    Button("\(level)%") {
                        store.update(provider.id) { p, _ in
                            p.alertLevels = selected ? p.thresholds.filter { $0 != level } : p.thresholds + [level]
                        }
                    }.buttonStyle(ChipButtonStyle(tint: selected ? provider.accent.color : nil, isSelected: selected))
                    .accessibilityValue(selected ? "On" : "Off")
                }
                Spacer()
                Toggle("When available again", isOn: Binding(
                    get: { provider.notifyOnRefill != false },
                    set: { value in store.update(provider.id) { p, _ in p.notifyOnRefill = value } }))
                    .controlSize(.small)
            }
            if !store.settings.notificationsEnabled {
                Text("Turn on the bell above to receive alerts.").foregroundStyle(.secondary)
            }
            Hairline()
            HStack {
                Text("Usage history").font(.system(size: 12, weight: .semibold))
                Spacer()
                if provider.weekly != nil && provider.session != nil {
                    Picker("Limit", selection: $plan) {
                        Text("5h").tag(false)
                        Text("Week").tag(true)
                    }.frame(width: 95)
                }
                Picker("Group by", selection: $weekly) {
                    Text("Daily").tag(false)
                    Text("Weekly").tag(true)
                }.frame(width: 125)
            }.labelsHidden().pickerStyle(.segmented).controlSize(.small)
            chart
            Text("Points used per period. Totals can exceed 100 after a refill.")
                .font(.system(size: 10.5)).foregroundStyle(.secondary)
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    if let session = provider.codingSession {
                        Text(session.end == nil ? "Coding now" : "Last coding session").fontWeight(.medium)
                        let duration = (session.end ?? store.now).timeIntervalSince(session.start)
                        Text("\(TimeText.compact(max(0, duration))) · \(amount(session.usage[kind])) points of \(provider.label(kind).lowercased()) quota")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Measure a coding session").fontWeight(.medium)
                        Text("Uses changes between quota readings.").foregroundStyle(.secondary)
                    }
                }
                Spacer()
                let running = provider.codingSession != nil && provider.codingSession?.end == nil
                Button(running ? "End Session" : "Start Session") {
                    store.flush()
                    store.update(provider.id) { p, now in
                        if running { p.codingSession?.end = now }
                        else { p.codingSession = CodingSession(start: now) }
                    }
                    store.flush()
                }.buttonStyle(ChipButtonStyle(tint: running ? .awake : nil)).disabled(provider.updatedAt == nil)
            }
            HStack {
                Text("Monthly fee · USD")
                TextField("0.00", text: $cost)
                    .quietField(isInvalid: invalid).frame(width: 76)
                    .focused($editingCost)
                    .onAppear { cost = provider.monthlyUSD.map { String($0) } ?? "" }
                    .onSubmit(saveCost)
                    .onChange(of: editingCost) { if !editingCost { saveCost() } }
                    .onDisappear { if editingCost { saveCost() } }
                Spacer()
                let days = provider.activeDays(now: store.now)
                if invalid {
                    Text("Enter a valid amount").foregroundStyle(Color.warning)
                } else if let fee = provider.monthlyUSD, days > 0 {
                    Text("\(days) active days · \((fee / Double(days)).formatted(.currency(code: "USD")))/day")
                } else {
                    Text("\(days) active days this month").foregroundStyle(.secondary)
                }
            }
        }.font(.system(size: 11)).monospacedDigit()
    }

    private func saveCost() {
        let value = cost.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let fee = Double(value)
        invalid = !value.isEmpty && (fee == nil || !(0...1_000_000).contains(fee ?? -1))
        guard !invalid else { return }
        store.update(provider.id) { p, _ in p.monthlyUSD = fee }
    }

    private func amount(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    private var chart: some View {
        let data = provider.buckets(weekly: weekly, now: store.now)
        let peak = max(1, data.map { $0.usage[kind] }.max() ?? 0)
        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(data, id: \.date) { day in
                let value = day.usage[kind]
                let label = weekly ? day.date.formatted(.dateTime.month(.abbreviated).day()) : day.date.formatted(.dateTime.weekday(.abbreviated))
                VStack(spacing: 4) {
                    Text(amount(value)).foregroundStyle(value > 0 ? .white : .secondary)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(value > 0 ? provider.accent.color : Color.notchBorder)
                        .frame(width: 26, height: max(2, 42 * value / peak))
                    Text(label).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .help("\(day.date.formatted(date: .abbreviated, time: .omitted)) · \(amount(value)) points")
            }
        }.font(.system(size: 10.5)).frame(height: 78, alignment: .bottom)
    }
}
