import SwiftUI

struct AIModelManagementView: View {
    @EnvironmentObject private var aiService: LiveAIService
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var models: [ModelBundle] = []
    @State private var isRefreshing = false
    @State private var diskUsage: UInt64 = 0
    @State private var downloadErrorMessage = ""
    @State private var isDownloadErrorPresented = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: RulyxSpacing.sm) {
                if isDownloadErrorPresented, !downloadErrorMessage.isEmpty {
                    RulyxBanner(
                        message: downloadErrorMessage,
                        style: .error,
                        actionTitle: loc("actions.ok")
                    ) {
                        isDownloadErrorPresented = false
                    }
                }

                if models.isEmpty, !isRefreshing {
                    EmptyStatePanel(
                        title: loc("ai.models.empty"),
                        message: loc("ai.models.empty_desc"),
                        systemImage: "brain",
                        primaryAction: .init(
                            title: loc("ai.models.refresh"),
                            systemImage: "arrow.clockwise"
                        ) {
                            Task { await refresh() }
                        }
                    )
                    .padding(.top, 24)
                } else {
                    RulyxHeroStrip(
                        value: formattedSize(Int64(diskUsage)),
                        label: loc("ai.models.storage"),
                        systemImage: "externaldrive.fill",
                        isLoading: isRefreshing
                    )

                    VStack(spacing: 0) {
                        ForEach(Array(models.enumerated()), id: \.element.id) { index, model in
                            ModelCard(
                                model: model,
                                state: aiService.downloadStates[model.id] ?? .notDownloaded,
                                onDownload: { Task { await downloadModel(model) } },
                                onCancel: { aiService.cancelDownload(model.id) },
                                onDelete: { Task { await deleteModel(model.id) } }
                            )
                            if index < models.count - 1 {
                                Rectangle()
                                    .fill(Color.rulyxSeparator)
                                    .frame(height: 1)
                                    .padding(.leading, 50)
                            }
                        }
                    }
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, RulyxSpacing.xl)
        }
        .background(Color.rulyxCanvas)
        .navigationTitle(loc("ai.models.title"))
        .toolbarTitleDisplayMode(.inline)
        .refreshable { await refresh() }
        .task { await refresh() }
    }

    private func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        try? await aiService.refreshCatalog()
        models = await aiService.catalog
        diskUsage = aiService.totalDiskUsage()
    }

    private func downloadModel(_ model: ModelBundle) async {
        do {
            try await aiService.download(model)
        } catch {
            downloadErrorMessage = error.localizedDescription
            isDownloadErrorPresented = true
        }
        diskUsage = aiService.totalDiskUsage()
    }

    private func deleteModel(_ modelID: String) async {
        try? await aiService.delete(modelID)
        diskUsage = aiService.totalDiskUsage()
    }

    private func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter().string(fromByteCount: bytes)
    }
}

// MARK: - ModelCard

private struct ModelCard: View {
    private enum PendingAction {
        case download
        case delete
    }

    let model: ModelBundle
    let state: ModelDownloadState
    let onDownload: () -> Void
    let onCancel: () -> Void
    let onDelete: () -> Void
    @State private var pendingAction = PendingAction.download
    @State private var isConfirmationPresented = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: RulyxSpacing.sm) {
                RulyxIconTile(systemImage: roleIcon, tint: roleColor, size: 30)

                VStack(alignment: .leading, spacing: 1) {
                    Text(model.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)

                    HStack(spacing: 4) {
                        Text(formattedSize(model.fileSize))
                            .monospacedDigit()
                        Text("\u{00B7}")
                        Text(roleLabel)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                Spacer(minLength: RulyxSpacing.xxs)

                stateIndicator
            }
            .padding(.horizontal, RulyxSpacing.md)
            .padding(.vertical, 10)
            .frame(minHeight: 44)

            if !model.description.isEmpty {
                Text(model.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.bottom, 8)
            }

            if case let .downloading(progress) = state {
                VStack(spacing: RulyxSpacing.xs) {
                    ProgressView(value: progress, total: 1.0)
                        .progressViewStyle(.linear)
                        .tint(.skyPrimary)

                    HStack(spacing: RulyxSpacing.xs) {
                        Text("\(Int(progress * 100))%")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Button(loc("actions.cancel"), action: onCancel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.skyPrimary)
                            .buttonStyle(.plain)
                            .frame(minHeight: 32)
                    }
                }
                .padding(.horizontal, RulyxSpacing.md)
                .padding(.bottom, 10)
                .accessibilityElement(children: .combine)
            }
        }
        .confirmationDialog(
            model.name,
            isPresented: $isConfirmationPresented,
            titleVisibility: .visible
        ) {
            switch pendingAction {
            case .download:
                Button(loc("ai.models.download"), action: onDownload)
            case .delete:
                Button(loc("ai.models.delete"), role: .destructive, action: onDelete)
            }
            Button(loc("actions.cancel"), role: .cancel) {}
        }
    }

    @ViewBuilder
    private var stateIndicator: some View {
        switch state {
        case .notDownloaded:
            Button(loc("ai.models.download")) {
                pendingAction = .download
                isConfirmationPresented = true
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.skyPrimary)
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .contentShape(Rectangle())

        case let .downloading(progress):
            Text("\(Int(progress * 100))%")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.skyPrimary)

        case .ready:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.successGreen)
                    .accessibilityHidden(true)
                Button(loc("ai.models.delete"), role: .destructive) {
                    pendingAction = .delete
                    isConfirmationPresented = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.errorRed)
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }

        case let .failed(msg):
            VStack(alignment: .trailing, spacing: 0) {
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(Color.errorRed)
                    .lineLimit(1)
                Button(loc("ai.models.retry"), action: onDownload)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
                    .buttonStyle(.plain)
                    .frame(minHeight: 36)
            }
        }
    }

    private var roleIcon: String {
        switch model.role {
        case .textClassifier: "hand.raised.fill"
        case .textGenerator: "wand.and.stars"
        }
    }

    private var roleColor: Color {
        switch model.role {
        case .textClassifier: .warningOrange
        case .textGenerator: .skyPurple
        }
    }

    private var roleLabel: String {
        switch model.role {
        case .textClassifier: loc("ai.models.role.classifier")
        case .textGenerator: loc("ai.models.role.generator")
        }
    }

    private func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter().string(fromByteCount: bytes)
    }
}

#Preview {
    NavigationStack {
        AIModelManagementView()
            .environmentObject(PreviewAIService())
            .environmentObject(LocalizationManager.shared)
    }
}
