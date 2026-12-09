import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @State private var session = CleanupSession()
    @State private var isFolderPickerPresented = false
    @State private var isFolderListPresented = false
    @AppStorage(AppAppearance.storageKey)
    private var appearanceRawValue = AppAppearance.defaultValue.rawValue
    @Environment(\.colorScheme) private var systemColorScheme

    private var appearance: AppAppearance {
        AppAppearance(rawValue: appearanceRawValue) ?? .defaultValue
    }

    /// 当前生效的外观（`.system` 时跟随系统）。
    private var effectiveColorScheme: ColorScheme {
        appearance.colorScheme ?? systemColorScheme
    }

    var body: some View {
        @Bindable var session = session

        ZStack {
            AppBackground()

            if !session.hasRestored {
                ProgressView()
                    .controlSize(.large)
                    .tint(AppColor.brandPrimary)
            } else if session.folderURL == nil {
                WelcomeView(isLoading: session.isLoading) {
                    presentFolderAccess()
                }
            } else {
                LibraryView(
                    session: session,
                    onChooseFolder: presentFolderAccess
                )
            }
        }
        .tint(AppColor.brandPrimary)
        .environment(\.colorScheme, effectiveColorScheme)
        .onChange(of: effectiveColorScheme, initial: true) { _, scheme in
            StatusBarStyleModel.shared.setFallback(
                scheme == .dark ? .lightContent : .darkContent
            )
        }
        .task {
            await session.restoreLastFolder()
        }
        .fileImporter(
            isPresented: $isFolderPickerPresented,
            allowedContentTypes: [.folder, .image, .movie],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task {
                    await session.selectFolder(url)
                }
            case .failure(let error):
                guard (error as NSError).code != NSUserCancelledError else { return }
                session.alert = SessionAlert(
                    title: "无法打开文件或文件夹",
                    message: error.localizedDescription
                )
            }
        }
        .sheet(isPresented: $isFolderListPresented) {
            FolderListView(
                session: session,
                onAddFolder: { url in
                    isFolderListPresented = false
                    Task {
                        await session.selectFolder(url)
                    }
                },
                onOpenFolder: { folder in
                    isFolderListPresented = false
                    Task {
                        await session.activateFolder(folder)
                    }
                },
                onDeleteFolders: { folders in
                    Task {
                        for folder in folders {
                            await session.deleteFolderRecord(folder)
                        }
                        if session.folders.isEmpty {
                            isFolderListPresented = false
                        }
                    }
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(AppRadius.xl)
        }
        .overlay {
            if let alert = session.alert {
                AppDialog(
                    title: alert.title,
                    message: alert.message,
                    actions: sessionAlertActions(for: alert)
                )
            }
        }
    }

    private func sessionAlertActions(
        for alert: SessionAlert
    ) -> [AppDialogAction] {
        guard let recovery = alert.folderRecovery else {
            return [
                AppDialogAction(title: "好", kind: .cancel) {
                    session.alert = nil
                }
            ]
        }

        let primary: AppDialogAction
        switch recovery {
        case .reauthorize:
            primary = AppDialogAction(title: "重新选择") {
                session.alert = nil
                isFolderPickerPresented = true
            }
        case .retry(let retry):
            primary = AppDialogAction(title: "重试") {
                session.alert = nil
                Task { await retry() }
            }
        }

        return [
            primary,
            AppDialogAction(title: "取消", kind: .cancel) {
                session.alert = nil
            }
        ]
    }

    private func presentFolderAccess() {
        if session.hasFolderHistory {
            isFolderListPresented = true
        } else {
            isFolderPickerPresented = true
        }
    }
}

private struct FolderListView: View {
    let session: CleanupSession
    let onAddFolder: (URL) -> Void
    let onOpenFolder: (FolderRecord) -> Void
    let onDeleteFolders: ([FolderRecord]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isFolderPickerPresented = false
    @State private var foldersPendingDeletion: [FolderRecord] = []
    @State private var deletionPrompt = ""
    @State private var pickerError: FolderPickerError?
    @State private var isEditing = false
    @Namespace private var glassMorph
    @State private var selectedFolderIDs: Set<UUID> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    var body: some View {
        ZStack {
            ZStack(alignment: .top) {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(session.folders) { folder in
                            FolderRecordTile(
                                folder: folder,
                                cover: session.folderCover(for: folder),
                                coverImage: session.folderCoverImage(for: folder),
                                isActive: session.isActive(folder),
                                isEditing: isEditing,
                                isSelected: selectedFolderIDs.contains(folder.id),
                                onOpen: { onOpenFolder(folder) },
                                onSelect: { toggleSelection(for: folder) }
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
                .accessibilityIdentifier("folders.list")

                SheetTopScrim(background: AppColor.surfacePrimary)

                VStack(spacing: 0) {
                    header
                        .padding(.top, 24)

                    Spacer(minLength: 0)
                }
            }
            .background(AppColor.surfacePrimary.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomBar
            }
        }
        .overlay {
            if !foldersPendingDeletion.isEmpty {
                AppDialog(
                    title: deletionPrompt,
                    message: "本地文件夹和其中的文件不会被删除，之后仍可重新添加。",
                    actions: [
                        AppDialogAction(title: "移除记录", kind: .destructive) {
                            let folders = foldersPendingDeletion
                            foldersPendingDeletion = []
                            selectedFolderIDs.removeAll()
                            onDeleteFolders(folders)
                        },
                        AppDialogAction(title: "取消", kind: .cancel) {
                            foldersPendingDeletion = []
                        }
                    ]
                )
            }
        }
        .task {
            session.loadFolderCoversIfNeeded()
        }
        .task(id: session.folders.map(\.id)) {
            let folderIDs = Set(session.folders.map(\.id))
            selectedFolderIDs.formIntersection(folderIDs)
            if folderIDs.isEmpty {
                isEditing = false
            }
        }
        .fileImporter(
            isPresented: $isFolderPickerPresented,
            allowedContentTypes: [.folder, .image, .movie],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                onAddFolder(url)
            case .failure(let error):
                guard (error as NSError).code != NSUserCancelledError else { return }
                pickerError = FolderPickerError(message: error.localizedDescription)
            }
        }
        .overlay {
            if let pickerError {
                AppDialog(
                    title: "无法添加文件夹",
                    message: pickerError.message,
                    actions: [
                        AppDialogAction(title: "好", kind: .cancel) {
                            self.pickerError = nil
                        }
                    ]
                )
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 0) {
            Text("文件夹")
                .font(AppType.pageTitle)
                .foregroundStyle(AppColor.textPrimary)
                .overlay(alignment: .topLeading) {
                    // The visual design no longer shows a subtitle, but the
                    // folder count remains available to VoiceOver and UI tests.
                    Text("\(session.folders.count) 个文件夹")
                        .font(.system(size: 1, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary.opacity(0.01))
                        .frame(width: 1, height: 1)
                        .accessibilityHidden(false)
                        .allowsHitTesting(false)
                }

            Spacer(minLength: 0)

            CircularGlassToolButton(
                systemImage: "xmark",
                accessibilityLabel: "关闭",
                size: 50,
                action: close
            )
        }
        .frame(height: 50)
        .padding(.horizontal, 24)
    }

    @ViewBuilder
    private var bottomBar: some View {
        GlassEffectContainer(spacing: 29) {
            if isEditing {
                editingBar
            } else {
                defaultBar
            }
        }
    }

    private var defaultBar: some View {
        ZStack {
            selectFolderButton

            HStack(spacing: 0) {
                Spacer(minLength: 0)

                Button(action: beginEditing) {
                    DeleteFolderRecordGlyph(
                        color: AppColor.iconStroke,
                        size: 24
                    )
                    .frame(width: 60, height: 60)
                }
                .buttonStyle(
                    LiquidGlassPressStyle(
                        shape: Circle(),
                        glassID: "folders.edit",
                        glassNamespace: glassMorph
                    )
                )
                .accessibilityLabel("编辑文件夹")
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 60)
        .padding(.horizontal, 24)
        .padding(.bottom, 2)
    }

    private var editingBar: some View {
        HStack(spacing: 29) {
            Button(action: toggleSelectAll) {
                SelectAllGlyph(
                    color: allFoldersSelected ? .white : AppColor.iconStroke,
                    size: 24
                )
                .frame(width: 60, height: 60)
            }
            .buttonStyle(
                LiquidGlassPressStyle(
                    shape: Circle(),
                    tint: allFoldersSelected ? AppColor.brandPrimary : nil,
                    glassID: "folders.selectAll",
                    glassNamespace: glassMorph
                )
            )
            .accessibilityLabel(allFoldersSelected ? "取消全选" : "全选")

            Button(action: requestDeletion) {
                Text(deletionButtonTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(
                        selectedCount > 0
                            ? AppColor.delete
                            : AppColor.textTertiary
                    )
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .frame(width: 164, height: 60)
            }
            .buttonStyle(
                LiquidGlassPressStyle(
                    shape: Capsule(),
                    glassID: "folders.primary",
                    glassNamespace: glassMorph
                )
            )
            .disabled(selectedCount == 0)
            .accessibilityLabel(deletionButtonTitle)

            Button(action: endEditing) {
                Image(systemName: "xmark")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(AppColor.iconStroke)
                    .frame(width: 60, height: 60)
            }
            .buttonStyle(
                LiquidGlassPressStyle(
                    shape: Circle(),
                    glassID: "folders.edit",
                    glassNamespace: glassMorph
                )
            )
            .accessibilityLabel("退出编辑")
        }
        .frame(width: 342, height: 60)
        .padding(.bottom, 2)
    }

    private var deletionButtonTitle: String {
        selectedCount > 0 ? "删除 \(selectedCount) 项" : "删除"
    }

    private var selectFolderButton: some View {
        Button {
            Haptics.light()
            isFolderPickerPresented = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "plus")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(AppColor.brandPrimary)
                    .frame(width: 22, height: 22)
                    .background(
                        Color.white,
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )

                Text("选择文件夹")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 164, height: 60)
        }
        .buttonStyle(
            LiquidGlassPressStyle(
                shape: Capsule(),
                tint: AppColor.brandPrimary,
                glassID: "folders.primary",
                glassNamespace: glassMorph
            )
        )
        .accessibilityLabel("添加文件夹或文件")
    }

    private var allFoldersSelected: Bool {
        !session.folders.isEmpty && selectedCount == session.folders.count
    }

    private var selectedCount: Int {
        selectedFolderIDs.count
    }

    private func deletionTitle(for folders: [FolderRecord]) -> String {
        if folders.count == 1, let folder = folders.first {
            return "移除“\(folder.name)”记录？"
        }
        return "移除 \(folders.count) 个文件夹记录？"
    }

    private func close() {
        if isEditing {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                isEditing = false
                selectedFolderIDs.removeAll()
            }
            Haptics.light()
        } else {
            dismiss()
        }
    }

    private func endEditing() {
        Haptics.light()
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            isEditing = false
            selectedFolderIDs.removeAll()
        }
    }

    private func beginEditing() {
        Haptics.light()
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            isEditing = true
            selectedFolderIDs.removeAll()
        }
    }

    private func toggleSelection(for folder: FolderRecord) {
        Haptics.light()
        withAnimation(.easeInOut(duration: AppDuration.selection)) {
            if selectedFolderIDs.contains(folder.id) {
                selectedFolderIDs.remove(folder.id)
            } else {
                selectedFolderIDs.insert(folder.id)
            }
        }
    }

    private func toggleSelectAll() {
        Haptics.light()
        withAnimation(.easeInOut(duration: AppDuration.selection)) {
            if selectedFolderIDs.count == session.folders.count {
                selectedFolderIDs.removeAll()
            } else {
                selectedFolderIDs = Set(session.folders.map(\.id))
            }
        }
    }

    private func requestDeletion() {
        let selectedFolders = session.folders.filter {
            selectedFolderIDs.contains($0.id)
        }
        guard !selectedFolders.isEmpty else { return }
        Haptics.warning()
        deletionPrompt = deletionTitle(for: selectedFolders)
        withAnimation(
            reduceMotion ? nil : .easeOut(duration: AppDuration.selection)
        ) {
            foldersPendingDeletion = selectedFolders
        }
    }

}

private struct FolderRecordTile: View {
    let folder: FolderRecord
    let cover: MediaItem?
    let coverImage: UIImage?
    let isActive: Bool
    let isEditing: Bool
    let isSelected: Bool
    let onOpen: () -> Void
    let onSelect: () -> Void

    private let cornerRadius: CGFloat = 24

    var body: some View {
        Button {
            if isEditing {
                onSelect()
            } else {
                onOpen()
            }
        } label: {
            ZStack(alignment: .bottomLeading) {
                coverView

                if coverImage != nil {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.4)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 70)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }

                if isEditing {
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
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                }

                VStack(alignment: .leading, spacing: 4) {
                    if isActive {
                        Text("正在查看")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }

                    Text(folder.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(
                            coverImage == nil ? AppColor.textPrimary : .white
                        )
                        .lineLimit(1)
                }
                .padding(.leading, 18)
                .padding(.trailing, 12)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)

                if isEditing {
                    selectionIndicator
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(14)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: cornerRadius,
                    style: .continuous
                )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "文件夹记录：\(folder.name)\(isActive ? "，正在查看" : "")"
        )
        .accessibilityHint(
            isEditing
                ? (isSelected ? "取消选择" : "选择这个文件夹")
                : "打开这个文件夹"
        )
        .accessibilityAddTraits(isSelected && isEditing ? .isSelected : [])
        .animation(.easeInOut(duration: AppDuration.selection), value: isEditing)
        .animation(.easeInOut(duration: AppDuration.selection), value: isSelected)
    }

    private var selectionIndicator: some View {
        ZStack {
            Circle()
                .fill(isSelected ? Color.white : Color.clear)

            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppColor.brandPrimary)
            }
        }
        .frame(width: 26, height: 26)
        .overlay {
            Circle()
                .stroke(.white, lineWidth: isSelected ? 0 : 2)
        }
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var coverView: some View {
        if let coverImage {
            GeometryReader { proxy in
                Image(uiImage: coverImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            }
        } else {
            ZStack {
                AppColor.surfaceSecondary

                Image(systemName: "folder")
                    .font(.system(size: 54, weight: .ultraLight))
                    .foregroundStyle(AppColor.brandPrimary.opacity(0.28))
            }
        }
    }
}

private struct FolderPickerError: Identifiable {
    let id = UUID()
    let message: String
}
