import SwiftUI

// MARK: - 远程图片缩略图（缓存由 RemoteImageLoader 统一维护）
struct RemoteThumbnail: View {
    let urlString: String

    @State private var image: NSImage?
    @State private var didRequest = false

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
            } else {
                Color.clear
                    .onAppear { loadIfNeeded() }
            }
        }
    }

    private func loadIfNeeded() {
        guard !didRequest else { return }
        didRequest = true

        RemoteImageLoader.shared.load(urlString: urlString) { image = $0 }
    }
}
