import SwiftUI

struct WelcomeView: View {
    let isLoading: Bool
    let onChooseFolder: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                AppEmptyState(
                    systemImage: "photo.on.rectangle",
                    title: "还没有导入内容",
                    message: "选择包含照片或视频的文件夹，开始整理。"
                )
                .frame(maxWidth: AppSize.maxContentWidth)
                .frame(maxWidth: .infinity)
                .frame(minHeight: proxy.size.height)
            }
            .scrollIndicators(.hidden)
            // Same treatment as the gallery command bar: a custom bar whose
            // placement is owned by the system, so both screens line up.
            .safeAreaBar(edge: .bottom) {
                AppBrandActionButton(
                    title: isLoading ? "正在读取" : "选择文件夹",
                    width: 164,
                    isLoading: isLoading,
                    action: onChooseFolder
                )
                .accessibilityIdentifier("welcome.chooseFolder")
            }
        }
        .background(AppBackground())
    }
}
