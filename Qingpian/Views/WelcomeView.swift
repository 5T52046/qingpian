import SwiftUI

struct WelcomeView: View {
    let isLoading: Bool
    let onChooseFolder: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: topSpacing(for: proxy.size.height))

                    brandMark

                    VStack(spacing: 14) {
                        Text("清片")
                            .font(AppType.display)
                            .foregroundStyle(AppColor.textPrimary)

                        Text("把不必要的图片和视频，一张张滑出去。")
                            .font(AppType.body)
                            .foregroundStyle(AppColor.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 36)

                    steps
                        .padding(.top, 20)

                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 24)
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

    private func topSpacing(for height: CGFloat) -> CGFloat {
        max(28, min(108, height * 0.139))
    }

    private var brandMark: some View {
        Image("BrandMark")
            .resizable()
            .scaledToFill()
            .frame(width: 120, height: 120)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(AppColor.divider, lineWidth: 1)
            }
            .accessibilityHidden(true)
    }

    private var steps: some View {
        HStack(spacing: 12) {
            WelcomeStep(
                systemImage: "folder.badge.plus",
                title: "选择文件夹"
            )

            WelcomeStep(
                systemImage: "hand.draw",
                title: "左右滑浏览"
            )

            WelcomeStep(
                systemImage: "trash",
                title: "上滑标记"
            )
        }
    }
}

private struct WelcomeStep: View {
    let systemImage: String
    let title: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(AppColor.brandPrimary)
                .frame(height: 40)

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppColor.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(height: 22)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 110)
        .background(
            AppColor.surfacePrimary,
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}
