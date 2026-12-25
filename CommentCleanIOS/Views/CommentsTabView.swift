import SwiftUI

struct CommentsTabView: View {
    @Bindable var store: AppStore
    var openAccountsTab: () -> Void
    var openQueueTab: () -> Void

    @State private var showFilterSheet = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerRow
                        searchBar

                        if store.stats.demoCount > 0 {
                            demoBanner
                        }

                        if let reason = store.pauseReason, store.queueState == .paused {
                            pauseBanner(reason)
                        }

                        statsStrip

                        if store.stats.total == 0 {
                            onboardingEmptyState
                        } else {
                            filterChipsRow
                            listMetaBar
                            commentsListSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, store.selectedIds.isEmpty ? 28 : 96)
                }
                .background(M3Color.shell.ignoresSafeArea())

                if !store.selectedIds.isEmpty {
                    floatingBulkBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.24), value: store.selectedIds.count)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(
                isPresented: Binding(
                    get: { store.confirmQueueIds != nil },
                    set: { if !$0 { store.confirmQueueIds = nil } }
                )
            ) {
                confirmDeleteSheet
                    .presentationDetents([.height(290)])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showFilterSheet) {
                advancedFilterSheet
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .onChange(of: store.searchQuery) { _, _ in store.applyFilters() }
        .onChange(of: store.keywordsText) { _, _ in store.applyFilters() }
        .onChange(of: store.platformFilter) { _, _ in store.applyFilters() }
        .onChange(of: store.statusFilter) { _, _ in store.applyFilters() }
        .onChange(of: store.riskOnly) { _, _ in store.applyFilters() }
        .onChange(of: store.sortOldestFirst) { _, _ in store.applyFilters() }
        .onChange(of: store.dateRangePreset) { _, _ in store.applyFilters() }
        .onChange(of: store.customFromDate) { _, _ in store.applyFilters() }
        .onChange(of: store.customToDate) { _, _ in store.applyFilters() }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(M3Color.primary)
                    .frame(width: 38, height: 38)
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("CommentClean")
                    .font(.system(size: 17.5, weight: .bold))
                    .foregroundStyle(M3Color.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: true, vertical: false)
                Text("Local-First MVP")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(M3Color.textMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                store.toggleDryRun()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: store.queueSettings.dryRun ? "flask.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text(store.queueSettings.dryRun ? "Simulyasiya" : "Canlı")
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(store.queueSettings.dryRun ? M3Color.safeBg : M3Color.dangerBg)
                .foregroundStyle(store.queueSettings.dryRun ? M3Color.safeText : M3Color.dangerText)
                .clipShape(Capsule())
            }
            .fixedSize(horizontal: true, vertical: false)

            Button {
                store.showImportPicker = true
            } label: {
                Image(systemName: "square.and.arrow.down.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(M3Color.primary)
                    .clipShape(Circle())
            }
            .accessibilityLabel("Arxiv yüklə")
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(M3Color.textSecondary)
            TextField("Şərh mətni, video adı və ya açar söz...", text: $store.searchQuery)
                .font(.system(size: 14))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !store.searchQuery.isEmpty {
                Button {
                    store.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(M3Color.textMuted)
                }
            }
            Button {
                showFilterSheet = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(store.hasActiveAdvancedFilters ? M3Color.primary : M3Color.textSecondary)
                    if store.hasActiveAdvancedFilters {
                        Circle()
                            .fill(M3Color.primary)
                            .frame(width: 7, height: 7)
                            .offset(x: 3, y: -3)
                    }
                }
            }
            .accessibilityLabel("Ətraflı filtr")
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
        .background(M3Color.surfaceVariant)
        .clipShape(Capsule())
    }

    private var demoBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(M3Color.primary)
            Text("\(store.stats.demoCount) demo şərh göstərilir.")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(M3Color.onPrimaryContainer)
            Spacer()
            Button("Demo sil") {
                store.clearDemo()
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white)
            .foregroundStyle(M3Color.onPrimaryContainer)
            .clipShape(Capsule())
        }
        .padding(12)
        .m3Card(cornerRadius: 14, borderColor: M3Color.primaryContainer, background: M3Color.surfaceVariant)
    }

    private func pauseBanner(_ reason: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(M3Color.warnText)
            VStack(alignment: .leading, spacing: 6) {
                Text("Növbə dayandırılıb")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(M3Color.warnText)
                Text(reason)
                    .font(.system(size: 12))
                    .foregroundStyle(M3Color.warnText)
                Button("Növbəyə keç") { openQueueTab() }
                    .font(.system(size: 12, weight: .semibold))
            }
            Spacer()
        }
        .padding(12)
        .m3Card(cornerRadius: 14, borderColor: Color(hex: 0xFEEFC3), background: M3Color.warnBg)
    }

    private var statsStrip: some View {
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return LazyVGrid(columns: cols, spacing: 10) {
            statTile(title: "Cəmi şərh", value: "\(store.stats.total)", color: M3Color.text)
            statTile(title: "Riskli / köhnə", value: "\(store.stats.riskCount)", color: M3Color.warnText)
            statTile(title: "Növbədə", value: "\(store.queuedCount)", color: M3Color.primary)
            statTile(title: "Silindi (arxivdə)", value: "\(store.stats.deleted)", color: M3Color.safeText)
        }
    }

    private func statTile(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(M3Color.textMuted)
            Text(value)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .m3Card(cornerRadius: 16)
    }

    private var onboardingEmptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(M3Color.primaryContainer)
                    .frame(width: 56, height: 56)
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(M3Color.primary)
            }
            Text("Hələ heç bir şərh yüklənməyib")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(M3Color.text)
            Text("YouTube və Instagram şərhlərinizi görmək üçün aşağıdakı 3 yoldan birini seçin.")
                .font(.system(size: 13))
                .foregroundStyle(M3Color.textMuted)
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                onboardingCard(
                    step: "ADDIM 1 · ƏN SÜRƏTLİ",
                    title: "Arxiv Faylı Yüklə",
                    detail: "Google Takeout (comments.csv) və ya Meta JSON faylını Files-dan seçin.",
                    buttonTitle: "Fayl seç",
                    tint: M3Color.primary
                ) {
                    store.showImportPicker = true
                }

                onboardingCard(
                    step: "ADDIM 2 · CANLI SESSİYA",
                    title: "Hesaba Qoşul",
                    detail: "Daxili WKWebView ilə YouTube və Instagram sessiyasından şərhləri çəkin.",
                    buttonTitle: "Hesablara keç",
                    tint: M3Color.text
                ) {
                    openAccountsTab()
                }

                onboardingCard(
                    step: "ADDIM 3 · TEST",
                    title: "Demo Məlumatlarla Sına",
                    detail: "Axtarış, risk filtri, növbə və ehtiyat arxivi 1 kliklə dərhal sınayın.",
                    buttonTitle: "Demo yüklə",
                    tint: M3Color.onPrimaryContainer
                ) {
                    store.seedDemo()
                }
            }
        }
        .padding(.vertical, 16)
    }

    private func onboardingCard(
        step: String,
        title: String,
        detail: String,
        buttonTitle: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(step)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(M3Color.primary)
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(M3Color.text)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(M3Color.textSecondary)
            Button(action: action) {
                Text(buttonTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(tint)
                    .clipShape(Capsule())
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .m3Card(cornerRadius: 18)
    }

    private var filterChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip("Hamısı (\(store.stats.total))", selected: store.platformFilter == nil) {
                    store.platformFilter = nil
                }
                filterChip("YouTube (\(store.stats.youtubeTotal))", selected: store.platformFilter == .youtube) {
                    store.platformFilter = .youtube
                }
                filterChip("Instagram (\(store.stats.instagramTotal))", selected: store.platformFilter == .instagram) {
                    store.platformFilter = .instagram
                }
                filterChip(
                    "Riskli (\(store.stats.riskCount))",
                    selected: store.riskOnly,
                    isWarn: true
                ) {
                    store.riskOnly.toggle()
                }

                Menu {
                    Button("Bütün statuslar") { store.statusFilter = nil }
                    ForEach(CommentStatus.allCases.filter { $0 != .deleting }) { st in
                        Button(st.label) { store.statusFilter = st }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(store.statusFilter?.label ?? "Status")
                        Image(systemName: "chevron.down").font(.system(size: 10))
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Color.white)
                    .foregroundStyle(M3Color.textSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(M3Color.outlineStrong, lineWidth: 1))
                }

                Button {
                    showFilterSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.system(size: 11))
                        Text(store.dateRangePreset == .all ? "Tarix" : store.dateRangePreset.label)
                    }
                    .font(.system(size: 12.5, weight: store.dateRangePreset == .all ? .medium : .semibold))
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(store.dateRangePreset == .all ? Color.white : M3Color.primaryContainer)
                    .foregroundStyle(store.dateRangePreset == .all ? M3Color.textSecondary : M3Color.onPrimaryContainer)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(store.dateRangePreset == .all ? M3Color.outlineStrong : Color.clear, lineWidth: 1)
                    )
                }

                Button {
                    store.sortOldestFirst.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down").font(.system(size: 11))
                        Text(store.sortOldestFirst ? "Ən köhnələr" : "Ən yenilər")
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Color.white)
                    .foregroundStyle(M3Color.textSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(M3Color.outlineStrong, lineWidth: 1))
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func filterChip(_ title: String, selected: Bool, isWarn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if isWarn {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                }
                Text(title)
                    .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
            }
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(
                selected
                    ? (isWarn ? M3Color.warnBg : M3Color.primaryContainer)
                    : Color.white
            )
            .foregroundStyle(
                selected
                    ? (isWarn ? M3Color.warnText : M3Color.onPrimaryContainer)
                    : M3Color.textSecondary
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(selected ? Color.clear : M3Color.outlineStrong, lineWidth: 1)
            )
        }
    }

    private var advancedFilterSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sıralama")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(M3Color.text)
                        HStack(spacing: 8) {
                            filterChip("Ən yenilər birinci", selected: !store.sortOldestFirst) {
                                store.sortOldestFirst = false
                            }
                            filterChip("Ən köhnələr birinci", selected: store.sortOldestFirst) {
                                store.sortOldestFirst = true
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tarix aralığı")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(M3Color.text)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 8)], alignment: .leading, spacing: 8) {
                            ForEach(DateRangePreset.allCases) { preset in
                                filterChip(preset.label, selected: store.dateRangePreset == preset) {
                                    store.dateRangePreset = preset
                                }
                            }
                        }

                        if store.dateRangePreset == .custom {
                            VStack(spacing: 10) {
                                DatePicker(
                                    "Başlanğıc tarix",
                                    selection: $store.customFromDate,
                                    in: ...Date(),
                                    displayedComponents: .date
                                )
                                DatePicker(
                                    "Son tarix",
                                    selection: $store.customToDate,
                                    in: ...Date(),
                                    displayedComponents: .date
                                )
                            }
                            .font(.system(size: 13.5))
                            .padding(12)
                            .m3Card(cornerRadius: 14, background: M3Color.shell)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Status")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(M3Color.text)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                filterChip("Hamısı", selected: store.statusFilter == nil) {
                                    store.statusFilter = nil
                                }
                                ForEach(CommentStatus.allCases.filter { $0 != .deleting }) { st in
                                    filterChip(st.label, selected: store.statusFilter == st) {
                                        store.statusFilter = st
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Açar söz filtri (vergüllə)")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(M3Color.text)
                        TextField("Məs: scam, link, köhnə", text: $store.keywordsText)
                            .font(.system(size: 13.5))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .frame(height: 42)
                            .m3Card(cornerRadius: 12, borderColor: M3Color.outlineStrong)
                    }

                    Toggle("Yalnız riskli / köhnə şərhləri göstər", isOn: $store.riskOnly)
                        .font(.system(size: 14, weight: .medium))
                        .tint(M3Color.primary)
                }
                .padding(18)
            }
            .background(Color.white)
            .navigationTitle("Filtrlər və Sıralama")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Sıfırla") {
                        store.resetFilters()
                    }
                    .foregroundStyle(M3Color.dangerText)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tətbiq et") {
                        store.applyFilters()
                        showFilterSheet = false
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private var keywordFilterField: some View {
        HStack(spacing: 8) {
            Image(systemName: "tag")
                .foregroundStyle(M3Color.textMuted)
            TextField("Xüsusi açar sözlər (vergüllə): scam, link, köhnə", text: $store.keywordsText)
                .font(.system(size: 13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !store.keywordsText.isEmpty {
                Button("Təmizlə") { store.keywordsText = "" }
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .m3Card(cornerRadius: 12, borderColor: M3Color.outlineStrong)
    }

    private var listMetaBar: some View {
        let allSelected = !store.selectableComments.isEmpty
            && store.selectableComments.allSatisfy { store.selectedIds.contains($0.id) }
        return HStack {
            Button {
                store.toggleSelectAll()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: allSelected ? "checkmark.square.fill" : "square")
                        .foregroundStyle(allSelected ? M3Color.primary : M3Color.textMuted)
                    Text("Hamısını seç (\(store.selectableComments.count))")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(M3Color.textSecondary)
                }
            }
            .disabled(store.selectableComments.isEmpty)

            Spacer()
            Text("Göstərilən: \(store.comments.count)")
                .font(.system(size: 12.5))
                .foregroundStyle(M3Color.textMuted)
        }
        .padding(.horizontal, 4)
    }

    private var commentsListSection: some View {
        LazyVStack(spacing: 10) {
            if store.comments.isEmpty {
                VStack(spacing: 10) {
                    Text("Seçilmiş filtrlərə uyğun şərh tapılmadı.")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(M3Color.textSecondary)
                    Button("Filtrləri sıfırla") {
                        store.resetFilters()
                    }
                    .font(.system(size: 13, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .m3Card(cornerRadius: 16, background: M3Color.surfaceVariant)
            } else {
                ForEach(store.comments) { item in
                    commentRow(item)
                }
            }
        }
    }

    private func commentRow(_ item: CommentItem) -> some View {
        let isSelected = store.selectedIds.contains(item.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                if item.canSelectForDeletion {
                    Button {
                        store.toggleSelect(item.id)
                    } label: {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundStyle(isSelected ? M3Color.primary : M3Color.outlineStrong)
                    }
                } else {
                    Image(systemName: item.status == .deleted ? "checkmark.circle.fill" : "clock.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(item.status == .deleted ? M3Color.safeText : M3Color.primary)
                }

                PlatformBadge(platform: item.platform)
                StatusBadge(status: item.status)

                if item.isDemo {
                    Text("Demo")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color(hex: 0xEEF2FF))
                        .foregroundStyle(Color(hex: 0x3730A3))
                        .clipShape(Capsule())
                }

                Spacer()
                Text(AzDateFormatter.formatDate(item.commentedAt))
                    .font(.system(size: 11.5))
                    .foregroundStyle(M3Color.textMuted)
            }

            Text(item.commentText)
                .font(.system(size: 14.5))
                .foregroundStyle(item.status == .deleted ? M3Color.textMuted : M3Color.text)
                .fixedSize(horizontal: false, vertical: true)

            if let urlStr = item.targetUrl, let url = URL(string: urlStr) {
                Link(destination: url) {
                    HStack(spacing: 4) {
                        Text(item.targetTitle ?? "Orijinal posta keç")
                            .lineLimit(1)
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(M3Color.primary)
                }
            } else if let title = item.targetTitle {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(M3Color.textMuted)
            }

            if !item.riskReasons.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(item.riskReasons, id: \.self) { reason in
                            HStack(spacing: 4) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 9.5))
                                Text(reason)
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(M3Color.warnBg)
                            .foregroundStyle(M3Color.warnText)
                            .clipShape(Capsule())
                        }
                    }
                }
            }

            if let err = item.errorMessage {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(M3Color.dangerText)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(M3Color.dangerBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if item.canSelectForDeletion {
                HStack(spacing: 8) {
                    Spacer()
                    if item.status == .failed {
                        Button("Geri al") {
                            store.restoreComment(item.id)
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(M3Color.surfaceVariant)
                        .foregroundStyle(M3Color.textSecondary)
                        .clipShape(Capsule())
                    }
                    Button {
                        store.confirmQueueIds = [item.id]
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                            Text("Sil")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(M3Color.dangerBg)
                        .foregroundStyle(M3Color.dangerText)
                        .clipShape(Capsule())
                    }
                }
            }
        }
        .padding(14)
        .m3Card(
            cornerRadius: 16,
            borderColor: isSelected ? M3Color.primary : M3Color.outline,
            background: isSelected ? Color(hex: 0xF4F8FE) : (item.status == .deleted ? Color(hex: 0xFAFBFC) : .white)
        )
    }

    private var floatingBulkBar: some View {
        HStack(spacing: 12) {
            Text("\(store.selectedIds.count) şərh seçildi")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
            Spacer()
            Button {
                store.confirmQueueIds = Array(store.selectedIds)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "trash.fill").font(.system(size: 12))
                    Text("Sil")
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(M3Color.dangerText)
                .foregroundStyle(.white)
                .clipShape(Capsule())
            }
            Button("Ləğv") {
                store.selectedIds.removeAll()
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(M3Color.primaryContainer)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(M3Color.onPrimaryContainer)
        .clipShape(Capsule())
        .shadow(color: M3Color.onPrimaryContainer.opacity(0.28), radius: 14, y: 6)
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
    }

    private var confirmDeleteSheet: some View {
        let count = store.confirmQueueIds?.count ?? 0
        let dryRun = store.queueSettings.dryRun
        return VStack(alignment: .leading, spacing: 14) {
            Text("Silmə Növbəsini Təsdiqlə")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(M3Color.text)

            Text("\(count) şərh silmə növbəsinə əlavə ediləcək.")
                .font(.system(size: 14))
                .foregroundStyle(M3Color.textSecondary)

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: dryRun ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(dryRun ? M3Color.primary : M3Color.dangerText)
                Text(
                    dryRun
                        ? "Simulyasiya (Dry-Run) aktivdir: real hesablara toxunulmayacaq, yalnız lokal ehtiyat arxivə yazılıb silindi kimi işarələnəcək."
                        : "Canlı Silmə aktivdir: şərhlər hesabdan real olaraq silinəcək. Silməzdən əvvəl nüsxə Ehtiyat Arxivdə saxlanılır."
                )
                .font(.system(size: 13))
                .foregroundStyle(dryRun ? M3Color.onPrimaryContainer : M3Color.dangerText)
            }
            .padding(12)
            .m3Card(
                cornerRadius: 14,
                borderColor: dryRun ? M3Color.primaryContainer : Color(hex: 0xFAD2CF),
                background: dryRun ? M3Color.surfaceVariant : M3Color.dangerBg
            )

            Spacer()

            HStack(spacing: 10) {
                Button {
                    store.confirmQueueIds = nil
                } label: {
                    Text("Ləğv et")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(M3Color.surfaceVariant)
                        .foregroundStyle(M3Color.text)
                        .clipShape(Capsule())
                }
                Button {
                    let ids = store.confirmQueueIds ?? []
                    store.confirmQueueIds = nil
                    store.enqueueAndStart(ids)
                } label: {
                    Text(dryRun ? "Simulyasiyanı Başlat" : "Canlı Silməni Başlat")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(dryRun ? M3Color.primary : M3Color.dangerText)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(22)
        .background(Color.white)
    }
}
