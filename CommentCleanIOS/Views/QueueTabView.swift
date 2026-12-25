import SwiftUI

struct QueueTabView: View {
    @Bindable var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    controlsCard

                    if let reason = store.pauseReason, store.queueState == .paused {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("İstifadəçi təsdiqi tələb olunur", systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(M3Color.warnText)
                            Text(reason)
                                .font(.system(size: 12.5))
                                .foregroundStyle(M3Color.warnText)
                            if let p = store.pausedPlatform {
                                Button("Brauzeri Aç (\(p.title))") {
                                    store.activeLoginPlatform = p
                                }
                                .font(.system(size: 12.5, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color.white)
                                .foregroundStyle(M3Color.warnText)
                                .clipShape(Capsule())
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .m3Card(cornerRadius: 16, borderColor: Color(hex: 0xFEEFC3), background: M3Color.warnBg)
                    }

                    kpiRow
                    settingsCard
                    logsCard
                }
                .padding(16)
            }
            .background(M3Color.shell.ignoresSafeArea())
            .navigationTitle("Silmə Növbəsi")
        }
    }

    private var controlsCard: some View {
        HStack(spacing: 10) {
            if store.queueState == .running {
                Button {
                    store.pauseQueue()
                } label: {
                    Label("Dayandır", systemImage: "pause.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(M3Color.warnBg)
                        .foregroundStyle(M3Color.warnText)
                        .clipShape(Capsule())
                }
            } else {
                Button {
                    store.startQueue()
                } label: {
                    Label("Növbəni Başlat", systemImage: "play.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(store.queuedCount == 0 ? M3Color.outline : M3Color.primary)
                        .foregroundStyle(store.queuedCount == 0 ? M3Color.textMuted : .white)
                        .clipShape(Capsule())
                }
                .disabled(store.queuedCount == 0)
            }

            Button {
                store.clearQueue()
            } label: {
                Text("Təmizlə")
                    .font(.system(size: 13.5, weight: .semibold))
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(M3Color.dangerBg)
                    .foregroundStyle(M3Color.dangerText)
                    .clipShape(Capsule())
            }
            .disabled(store.queuedCount == 0)
        }
    }

    private var kpiRow: some View {
        HStack(spacing: 10) {
            miniStat("Gözləyən", "\(store.queuedCount)", M3Color.primary)
            miniStat("Silindi", "\(store.processedInRun)", M3Color.safeText)
            miniStat("Xəta", "\(store.failedInRun)", M3Color.dangerText)
        }
    }

    private func miniStat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(M3Color.textMuted)
            Text(value)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .m3Card(cornerRadius: 16)
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Rate-Limiter Parametrləri")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Button(store.queueSettings.dryRun ? "Simulyasiya" : "Canlı") {
                    store.toggleDryRun()
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(store.queueSettings.dryRun ? M3Color.safeBg : M3Color.dangerBg)
                .foregroundStyle(store.queueSettings.dryRun ? M3Color.safeText : M3Color.dangerText)
                .clipShape(Capsule())
            }

            Stepper(
                "Min gecikmə: \(store.queueSettings.minDelayMs) ms",
                value: $store.queueSettings.minDelayMs,
                in: 500...20000,
                step: 500
            )
            .font(.system(size: 13.5))

            Stepper(
                "Max gecikmə: \(store.queueSettings.maxDelayMs) ms",
                value: $store.queueSettings.maxDelayMs,
                in: max(500, store.queueSettings.minDelayMs)...30000,
                step: 500
            )
            .font(.system(size: 13.5))

            Stepper(
                "Fasilə aralığı: \(store.queueSettings.batchPauseEvery) şərh",
                value: $store.queueSettings.batchPauseEvery,
                in: 5...100,
                step: 5
            )
            .font(.system(size: 13.5))
        }
        .padding(16)
        .m3Card(cornerRadius: 18)
    }

    private var logsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Canlı Əməliyyat Jurnalı")
                .font(.system(size: 15, weight: .bold))
            if store.logs.isEmpty {
                Text("Hələ jurnal qeydi yoxdur.")
                    .font(.system(size: 13))
                    .foregroundStyle(M3Color.textMuted)
            } else {
                ForEach(store.logs) { log in
                    HStack(alignment: .top, spacing: 8) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(logColor(log.level))
                            .frame(width: 3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(AzDateFormatter.formatTime(log.time))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(M3Color.textMuted)
                            Text(log.message)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(M3Color.text)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .m3Card(cornerRadius: 10, background: M3Color.shell)
                }
            }
        }
        .padding(16)
        .m3Card(cornerRadius: 18)
    }

    private func logColor(_ level: QueueLogItem.Level) -> Color {
        switch level {
        case .info: M3Color.primary
        case .success: M3Color.safeText
        case .warn: M3Color.warnText
        case .error: M3Color.dangerText
        }
    }
}
