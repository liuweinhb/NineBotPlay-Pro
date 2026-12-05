import ImageIO
import PhotosUI
import SwiftUI

struct PhotoCastView: View {
    let reservedTop: Int
    let onApply: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selection: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var zoom = 1.0
    @State private var offset = CGSize.zero
    @GestureState private var drag = CGSize.zero
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    PhotosPicker(selection: $selection, matching: .images) {
                        Label(photo == nil ? "从相册选择" : "更换图片", systemImage: "photo")
                    }.buttonStyle(.bordered)
                    if loading { ProgressView() }
                    if let error { Text(error).foregroundStyle(.orange) }
                    if let photo {
                        let preview = SmallDisplay.compose(photo, reservedTop: reservedTop, fill: true,
                                                           zoom: zoom, offset: combinedOffset)
                        Image(uiImage: preview)
                            .interpolation(.high).frame(width: 240, height: 320)
                            .overlay(alignment: .top) {
                                Text("仪表系统区域").font(.caption.bold()).foregroundStyle(.secondary)
                                    .frame(width: 240, height: CGFloat(reservedTop))
                                    .background(.white.opacity(0.09))
                            }
                            .clipShape(.rect(cornerRadius: 12))
                            .gesture(DragGesture()
                                .updating($drag) { value, state, _ in state = value.translation }
                                .onEnded { value in
                                    offset.width += value.translation.width / 240
                                    offset.height += value.translation.height / CGFloat(320 - reservedTop)
                                })
                        Slider(value: $zoom, in: 1...4).accessibilityLabel("图片缩放")
                        HStack {
                            Text("拖动图片调整裁切范围").font(.footnote).foregroundStyle(.secondary)
                            Spacer()
                            Button("复位") { offset = .zero; zoom = 1 }
                        }
                        Button("使用此裁切") {
                            onApply(SmallDisplay.compose(photo, reservedTop: reservedTop, fill: true,
                                                          zoom: zoom, offset: offset))
                            dismiss()
                        }.buttonStyle(.borderedProminent)
                    }
                }.padding()
            }
            .navigationTitle("图片投屏").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
            .task(id: selection) {
                guard let selection else { return }
                loading = true; error = nil
                do {
                    guard let data = try await selection.loadTransferable(type: Data.self),
                          let source = CGImageSourceCreateWithData(data as CFData, nil),
                          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                            kCGImageSourceThumbnailMaxPixelSize: 1600
                          ] as CFDictionary) else {
                        if !Task.isCancelled { error = "无法读取这张图片"; loading = false }
                        return
                    }
                    guard !Task.isCancelled else { return }
                    photo = UIImage(cgImage: image); zoom = 1; offset = .zero
                } catch {
                    if !Task.isCancelled { self.error = "无法读取这张图片" }
                }
                if !Task.isCancelled { loading = false }
            }
        }
    }

    private var combinedOffset: CGSize {
        CGSize(width: offset.width + drag.width / 240, height: offset.height + drag.height / CGFloat(320 - reservedTop))
    }
}
