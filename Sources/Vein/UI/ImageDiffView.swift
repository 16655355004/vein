import SwiftUI
import AppKit

/// P1-4: Fork 风格可视化图片 Diff 对比视图（支持并排对比 / 叠加滑块对比、棋盘透明底纹、分辨率与体积变化统计）。
struct ImageDiffView: View {
    enum CompareMode: String, CaseIterable, Identifiable {
        case sideBySide
        case slider

        var id: String { rawValue }
        var label: String {
            switch self {
            case .sideBySide: return "并排对比"
            case .slider: return "滑块对比"
            }
        }
    }

    let snapshot: ImageDiffSnapshot

    @State private var compareMode: CompareMode = .sideBySide
    @State private var sliderPosition: CGFloat = 0.5

    private var oldImage: NSImage? {
        snapshot.oldData.flatMap { NSImage(data: $0) }
    }

    private var newImage: NSImage? {
        snapshot.newData.flatMap { NSImage(data: $0) }
    }

    private var hasBothImages: Bool {
        oldImage != nil && newImage != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar: compare mode toggle + size delta summary
            HStack(spacing: 10) {
                if hasBothImages {
                    HStack(spacing: 1) {
                        ForEach(CompareMode.allCases) { mode in
                            let active = compareMode == mode
                            Button {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    compareMode = mode
                                }
                            } label: {
                                Text(mode.label)
                                    .font(.system(size: 10.8, weight: active ? .semibold : .medium))
                                    .foregroundColor(active ? VeinTheme.textPrimary : VeinTheme.textMuted)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3.5)
                                    .background(active ? VeinTheme.elevated : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(VeinTheme.midPane)
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .stroke(VeinTheme.hairline, lineWidth: 1)
                    )
                } else {
                    Text(newImage != nil ? "新增图片" : "已删除图片")
                        .font(.system(size: 10.8, weight: .semibold))
                        .foregroundColor(newImage != nil ? VeinTheme.addText : VeinTheme.delText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((newImage != nil ? VeinTheme.addText : VeinTheme.delText).opacity(0.14))
                        .clipShape(Capsule())
                }

                Spacer()

                if let deltaText = sizeDeltaSummary {
                    Text(deltaText)
                        .font(.system(size: 10.8, weight: .medium, design: .monospaced))
                        .foregroundColor(VeinTheme.textSecondary)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(VeinTheme.canvas)

            Rectangle()
                .fill(VeinTheme.hairline)
                .frame(height: 1)

            // Main comparison stage
            if hasBothImages, let oldImg = oldImage, let newImg = newImage {
                if compareMode == .sideBySide {
                    HStack(spacing: 16) {
                        imageCard(
                            title: "旧版本",
                            accent: VeinTheme.delText,
                            image: oldImg,
                            byteCount: snapshot.oldData?.count ?? 0
                        )
                        imageCard(
                            title: "新版本",
                            accent: VeinTheme.addText,
                            image: newImg,
                            byteCount: snapshot.newData?.count ?? 0
                        )
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    sliderStage(oldImg: oldImg, newImg: newImg)
                        .padding(20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if let newImg = newImage {
                imageCard(
                    title: "新版本",
                    accent: VeinTheme.addText,
                    image: newImg,
                    byteCount: snapshot.newData?.count ?? 0
                )
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let oldImg = oldImage {
                imageCard(
                    title: "旧版本（已删除）",
                    accent: VeinTheme.delText,
                    image: oldImg,
                    byteCount: snapshot.oldData?.count ?? 0
                )
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                DiffPlaceholderView(
                    icon: "photo",
                    title: "无法解码图片预览",
                    subtitle: snapshot.path
                )
            }
        }
        .background(VeinTheme.canvas)
    }

    private func imageCard(title: String, accent: Color, image: NSImage, byteCount: Int) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(accent)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.system(size: 11.2, weight: .semibold))
                    .foregroundColor(VeinTheme.textPrimary)
                Spacer()
                Text("\(pixelDimensions(of: image))  ·  \(ImageDiffSnapshot.formattedByteSize(byteCount))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(VeinTheme.textSecondary)
            }

            ZStack {
                ImageCheckerboardBackground()
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(VeinTheme.hairline, lineWidth: 1)
            )
        }
    }

    private func sliderStage(oldImg: NSImage, newImg: NSImage) -> some View {
        VStack(spacing: 10) {
            HStack {
                HStack(spacing: 5) {
                    Circle().fill(VeinTheme.delText).frame(width: 6, height: 6)
                    Text("左：旧版本 (\(pixelDimensions(of: oldImg)))")
                        .font(.system(size: 10.8, weight: .medium))
                        .foregroundColor(VeinTheme.textSecondary)
                }
                Spacer()
                Text("拖动中线对比细节")
                    .font(.system(size: 10.5))
                    .foregroundColor(VeinTheme.textMuted)
                Spacer()
                HStack(spacing: 5) {
                    Text("右：新版本 (\(pixelDimensions(of: newImg)))")
                        .font(.system(size: 10.8, weight: .medium))
                        .foregroundColor(VeinTheme.textSecondary)
                    Circle().fill(VeinTheme.addText).frame(width: 6, height: 6)
                }
            }

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let splitX = width * sliderPosition

                ZStack {
                    ImageCheckerboardBackground()

                    // Right (New) full layer
                    Image(nsImage: newImg)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(14)
                        .frame(width: geo.size.width, height: geo.size.height)

                    // Left (Old) clipped to [0 .. splitX]
                    Image(nsImage: oldImg)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(14)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .mask(
                            HStack(spacing: 0) {
                                Rectangle().frame(width: max(0, splitX))
                                Spacer(minLength: 0)
                            }
                        )

                    // Vertical divider line + handle
                    Rectangle()
                        .fill(VeinTheme.accent)
                        .frame(width: 2, height: geo.size.height)
                        .position(x: splitX, y: geo.size.height / 2)

                    ZStack {
                        Circle()
                            .fill(VeinTheme.elevated)
                            .frame(width: 28, height: 28)
                            .overlay(Circle().stroke(VeinTheme.accent, lineWidth: 1.5))
                            .shadow(color: Color.black.opacity(0.35), radius: 6, y: 2)
                        Image(systemName: "chevron.left.chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(VeinTheme.textPrimary)
                    }
                    .position(x: splitX, y: geo.size.height / 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(VeinTheme.hairline, lineWidth: 1)
                )
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let ratio = value.location.x / width
                            sliderPosition = min(max(ratio, 0.02), 0.98)
                        }
                )
            }
        }
    }

    private var sizeDeltaSummary: String? {
        guard let oldBytes = snapshot.oldData?.count,
              let newBytes = snapshot.newData?.count else {
            return nil
        }
        let delta = newBytes - oldBytes
        let sign = delta >= 0 ? "+" : "-"
        let oldStr = ImageDiffSnapshot.formattedByteSize(oldBytes)
        let newStr = ImageDiffSnapshot.formattedByteSize(newBytes)
        let deltaStr = ImageDiffSnapshot.formattedByteSize(abs(delta))
        return "\(oldStr) → \(newStr) (\(sign)\(deltaStr))"
    }

    private func pixelDimensions(of image: NSImage) -> String {
        if let rep = image.representations.first, rep.pixelsWide > 0 && rep.pixelsHigh > 0 {
            return "\(rep.pixelsWide) × \(rep.pixelsHigh)"
        }
        let w = Int(round(image.size.width))
        let h = Int(round(image.size.height))
        return "\(w) × \(h)"
    }
}

private struct ImageCheckerboardBackground: View {
    var body: some View {
        Canvas { context, size in
            let tile: CGFloat = 10
            let light = Color.gray.opacity(0.11)
            let dark = Color.gray.opacity(0.04)
            let cols = Int(ceil(size.width / tile))
            let rows = Int(ceil(size.height / tile))
            for r in 0..<rows {
                for c in 0..<cols {
                    let rect = CGRect(x: CGFloat(c) * tile, y: CGFloat(r) * tile, width: tile, height: tile)
                    context.fill(Path(rect), with: .color((r + c).isMultiple(of: 2) ? light : dark))
                }
            }
        }
    }
}
