import SwiftUI

struct MarkedItemsView: View {
    let session: CleanupSession
    let onClose: () -> Void
    /// Deletes every marked file from the selected folder.
    let onDeleteLocalFiles: () -> Void

    @State private var previewItem: MediaItem?
    @State private var previewSourceFrame: CGRect?
    @State private var tileFrames: [String: CGRect] = [:]
    @State private var selectedIDs: Set<String> = []
    @State private var showsDeleteOptions = false

    init(
        session: CleanupSession,
        onClose: @escaping () -> Void,
        onDeleteLocalFiles: @escaping () -> Void = {}
    ) {
        self.session = session
        self.onClose = onClose
        self.onDeleteLocalFiles = onDeleteLocalFiles
        let markedIDs = Set(session.markedForDeletion.map(\.id))
        _selectedIDs = State(initialValue: markedIDs)
    }

    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    private var items: [MediaItem] {
        session.markedForDeletion
    }

    private var allSelected: Bool {
        !items.isEmpty && selectedIDs.count == items.count
    }

    var body: some View {
        ZStack(alignment: .top) {
            if items.isEmpty {
                emptyState
            } else {
                grid
            }

            SheetTopScrim(background: AppColor.surfacePrimary)

            VStack(spacing: 0) {
                SheetHeader(
                    title: "已标记删除",
                    onClose: onClose
                )
                .padding(.top, 24)

                Spacer(minLength: 0)
            }
        }
        .background(AppColor.surfacePrimary.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            actionBar
        }
        .fullScreenCover(item: $previewItem) { item in
            MediaPreviewView(
                item: item,
                dismissTarget: previewSourceFrame
            )
        }
        .onChange(of: items.map(\.id)) {
            let currentIDs = Set(items.map(\.id))
            selectedIDs.formIntersection(currentIDs)
        }
        .overlay {
            if showsDeleteOptions {
                AppDialog(
                    title: "处理 \(items.count) 个已标记文件？",
                    message: "删除本地文件会从所选文件夹永久移除；仅移除记录会保留文件。",
                    actions: [
                        AppDialogAction(
                            title: "删除本地文件",
                            kind: .destructive
                        ) {
                            showsDeleteOptions = false
                            onDeleteLocalFiles()
                        },
                        AppDialogAction(title: "仅移除记录") {
                            showsDeleteOptions = false
                            removeAllMarks()
                        },
                        AppDialogAction(title: "取消", kind: .cancel) {
                            showsDeleteOptions = false
                        }
                    ]
                )
            }
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(items) { item in
                    Button {
                        toggleSelection(for: item)
                    } label: {
                        MarkedMediaTile(
                            item: item,
                            isSelected: selectedIDs.contains(item.id)
                        )
                    }
                    .buttonStyle(.plain)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: MarkedTileFrameKey.self,
                                value: [item.id: proxy.frame(in: .global)]
                            )
                        }
                    }
                    .accessibilityLabel(
                        selectedIDs.contains(item.id)
                            ? "\(item.name)，已选择"
                            : item.name
                    )
                    .accessibilityAddTraits(
                        selectedIDs.contains(item.id) ? .isSelected : []
                    )
                }
            }
            .frame(maxWidth: 354)
            // 30 pt below the title + close row.
            .padding(.top, 104)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeEffectStyle(.automatic, for: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onPreferenceChange(MarkedTileFrameKey.self) { tileFrames = $0 }
        .accessibilityIdentifier("marked.items")
    }

    private var emptyState: some View {
        VStack(spacing: 35) {
            AppEmptyStateBadge(systemImage: "trash.slash")

            VStack(spacing: 12) {
                Text("没有已标记文件")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)

                Text("在清理页标记文件后，可以在这里统一调整。")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(AppColor.textSecondary)
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AppSpacing.x8)
    }

    @Namespace private var glassMorph

    @ViewBuilder
    private var actionBar: some View {
        if items.isEmpty {
            EmptyView()
        } else {
            GlassEffectContainer(spacing: 29) {
                selectingBar
            }
            .padding(.bottom, 2)
        }
    }

    private var selectingBar: some View {
        HStack(spacing: 29) {
            Button {
                if allSelected {
                    selectedIDs.removeAll()
                } else {
                    selectedIDs = Set(items.map(\.id))
                }
                Haptics.light()
            } label: {
                SelectAllGlyph(
                    color: allSelected ? .white : AppColor.textTertiary,
                    size: 24
                )
                .frame(width: 60, height: 60)
            }
            .buttonStyle(
                LiquidGlassPressStyle(
                    shape: Circle(),
                    tint: allSelected ? AppColor.brandPrimary : nil,
                    glassID: "marked.selectAll",
                    glassNamespace: glassMorph
                )
            )
            .accessibilityLabel(allSelected ? "取消全选" : "全选")

            Button {
                let idsToUnmark = selectedIDs
                withAnimation(.easeInOut(duration: AppDuration.selection)) {
                    session.unmarkForDeletion(ids: idsToUnmark)
                    selectedIDs.removeAll()
                }
                Haptics.success()
            } label: {
                Text("撤销 \(selectedIDs.count) 项")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(
                        selectedIDs.isEmpty
                            ? AppColor.textPrimary
                            : AppColor.brandPrimary
                    )
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(width: 164, height: 60)
            }
            .buttonStyle(
                LiquidGlassPressStyle(
                    shape: Capsule(),
                    tint: selectedIDs.isEmpty ? nil : AppColor.brandSoft,
                    glassID: "marked.selection",
                    glassNamespace: glassMorph
                )
            )
            .disabled(selectedIDs.isEmpty || session.isDeleting)
            .accessibilityLabel("撤销 \(selectedIDs.count) 项")

            // Deleting the marked files lives here now: the cleanup page's
            // top bar no longer carries it (design 41:2058).
            Button {
                showsDeleteOptions = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(
                        session.isDeleting
                            ? AppColor.textTertiary
                            : AppColor.delete
                    )
                    .frame(width: 60, height: 60)
            }
            .buttonStyle(
                LiquidGlassPressStyle(
                    shape: Circle(),
                    glassID: "marked.delete",
                    glassNamespace: glassMorph
                )
            )
            .disabled(items.isEmpty || session.isDeleting)
            .accessibilityIdentifier("marked.delete")
            .accessibilityLabel("删除已标记文件")
        }
        .frame(width: 342)
    }

    private func removeAllMarks() {
        let ids = Set(items.map(\.id))
        withAnimation(.easeInOut(duration: AppDuration.selection)) {
            session.unmarkForDeletion(ids: ids)
            selectedIDs.removeAll()
        }
        Haptics.success()
    }

    private func toggleSelection(for item: MediaItem) {
        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
        Haptics.light()
    }
}

private struct MarkedMediaTile: View {
    let item: MediaItem
    let isSelected: Bool

    var body: some View {
        ZStack {
            ThumbnailView(item: item, animateLoadingTransition: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

            VStack(spacing: 0) {
                Spacer(minLength: 0)

                LinearGradient(
                    colors: [.clear, .black.opacity(0.4)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 68)
            }

            VStack(spacing: 0) {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.64), location: 0),
                        .init(color: .black.opacity(0.32), location: 0.48),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 56)

                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 4) {
                Spacer(minLength: 0)

                Text(item.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(item.formattedSize)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    statusCircle
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)
            .padding(.trailing, 14)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var statusCircle: some View {
        ZStack {
            if isSelected {
                Circle()
                    .fill(Color.white)
                    .frame(width: 26, height: 26)

                Image(systemName: "checkmark")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(AppColor.brandPrimary)
            } else {
                Circle()
                    .stroke(Color.white, lineWidth: 2)
                    .frame(width: 26, height: 26)
            }
        }
        .frame(width: 26, height: 26)
    }
}

private struct MarkedTileFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(
        value: inout [String: CGRect],
        nextValue: () -> [String: CGRect]
    ) {
        value.merge(nextValue()) { _, new in new }
    }
}
