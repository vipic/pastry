import Cocoa
import Combine
import OSLog

// MARK: - 剪贴板监听器
// 核心策略：50ms 定时器轮询 NSPasteboard.changeCount，检测变化后立即读取。
// 不使用 CGEvent tap（全键盘监听），避免隐私顾虑和系统事件链阻塞风险。
final class ClipboardMonitor: ObservableObject {

    // MARK: 单例
    nonisolated(unsafe) static let shared = ClipboardMonitor()

    // MARK: Published
    @Published private(set) var isRunning = false

    // MARK: 回调
    var onNewItem: ((ClipboardItem) -> Void)?

    // MARK: 私有状态
    private var lastChangeCount = 0
    private var captureGeneration = 0
    private let captureQueue = DispatchQueue(label: "com.nekutai.pastry.clipboard-processing", qos: .userInitiated)
    /// Pastry 自身的复制入口会立即播放反馈；监听器仍处理该变更，但不重复播音。
    private var copyFeedbackPlayedChangeCounts: Set<Int> = []
    private var timer: Timer?
    private let pollInterval: TimeInterval = 0.05   // 50ms，人耳无法感知延迟
    private let log = PastryLogger(category: "monitor")

    /// 自定义复制提示音
    private static let copySound: NSSound? = {
        guard let path = Bundle.main.path(forResource: "Copy", ofType: "aiff") else {
            PastryLogger(category: "monitor").warning(
                "找不到复制提示音资源",
                event: "monitor.copy_sound.missing"
            )
            return nil
        }
        let sound = NSSound(contentsOfFile: path, byReference: true)
        // 启动时预暖音频管线，避免首次复制的 play() 冷启动延迟。
        sound?.play()
        sound?.stop()
        return sound
    }()

    /// 暂停/恢复监听（仅主线程调用）
    private var suspendCount = 0
    var isSuspended: Bool { suspendCount > 0 }

    func suspend() {
        assert(Thread.isMainThread, "suspend() 必须在主线程调用")
        suspendCount += 1
    }

    func resume() {
        assert(Thread.isMainThread, "resume() 必须在主线程调用")
        guard suspendCount > 0 else { return }
        suspendCount -= 1
        if suspendCount == 0 {
            lastChangeCount = NSPasteboard.general.changeCount
        }
    }

    /// 清空剪贴板后同步计数器，避免监听器误检
    func syncChangeCount() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    /// 清空历史后，已快照但尚未发布的内容不应重新进入历史。
    func discardPendingCaptures() {
        assert(Thread.isMainThread)
        captureGeneration += 1
    }

    /// 标记当前剪贴板变更为 Pastry 自己写入，避免粘贴动作被当成一次复制并播放 Copy 音效。
    func ignoreCurrentChange() {
        syncChangeCount()
    }

    /// Pastry 自身的 ⌘C / 工具栏 / 右键复制入口在写入成功后调用。
    /// 先播放反馈，之后监听器仍会解析与入库，但不会再播一次。
    func playCopyFeedbackForCurrentChange() {
        assert(Thread.isMainThread, "复制反馈必须在主线程播放")
        // 50ms 内连续复制时中间 changeCount 可能不会被 poll 观测，只保留最新值避免集合累积。
        copyFeedbackPlayedChangeCounts = [NSPasteboard.general.changeCount]
        SoundFeedback.play(Self.copySound)
    }

    private init() {}

    // MARK: - 生命周期

    func prepareBeforeCaptures(_ work: @escaping @Sendable () -> Void) {
        captureQueue.async(execute: work)
    }

    func start(benchmark: Bool = false) {
        guard !isRunning else { return }
        // 清理必须排在首张图片准备之前，避免删除刚写入、尚未入库的图片。
        let cleanup: @Sendable () -> Void = {
            if let paths = DatabaseManager.shared.allImageContentPaths() {
                ImageCacheManager.shared.cleanupOrphans(activePaths: paths)
            }
        }
        if benchmark { captureQueue.sync(execute: cleanup) }
        else { captureQueue.async(execute: cleanup) }
        isRunning = true
        _ = Self.copySound

        lastChangeCount = NSPasteboard.general.changeCount

        let t = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.poll()
        }
        t.tolerance = pollInterval * 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t

        log.info(
            "剪贴板监听已启动",
            event: "monitor.started",
            metadata: ["poll_interval_ms": String(Int(pollInterval * 1_000))]
        )
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        captureGeneration += 1
        isRunning = false
        log.info("剪贴板监听已停止", event: "monitor.stopped")
    }

    // MARK: - 轮询

    private func resolveSourceApp(for pasteboard: NSPasteboard) -> (name: String?, bundleID: String?) {
        let frontApp = NSWorkspace.shared.frontmostApplication
        guard let bundleID = Self.resolvedSourceBundleID(from: pasteboard, frontmostBundleID: frontApp?.bundleIdentifier)
        else { return (nil, nil) }
        if bundleID == "com.agilebits.onepassword", Self.isOnePasswordPasteboard(pasteboard.types) {
            return ("1Password", bundleID)
        }
        let name = bundleID == frontApp?.bundleIdentifier ? frontApp?.localizedName :
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
                .map { FileManager.default.displayName(atPath: $0.path) }
                .map { ($0 as NSString).deletingPathExtension }
        return (name ?? bundleID, bundleID)
    }

    /// 显式空来源表示未知，不等同于标记缺失；前台应用仍只是无标记时的推测。
    static func resolvedSourceBundleID(from pasteboard: NSPasteboard, frontmostBundleID: String?) -> String? {
        if pasteboard.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.source")) == true {
            return sourceBundleID(from: pasteboard)
        }
        if isOnePasswordPasteboard(pasteboard.types) { return "com.agilebits.onepassword" }
        return frontmostBundleID
    }

    static func sourceBundleID(from pasteboard: NSPasteboard) -> String? {
        let marker = NSPasteboard.PasteboardType("org.nspasteboard.source")
        guard let value = pasteboard.string(forType: marker)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }

    private func poll() {
        guard !isSuspended else { return }

        let pb = NSPasteboard.general
        let currentChange = pb.changeCount

        guard currentChange != lastChangeCount else { return }
        lastChangeCount = currentChange
        let shouldPlayCopyFeedback = copyFeedbackPlayedChangeCounts.remove(currentChange) == nil

        processChange(from: pb, expectedChange: currentChange, shouldPlayCopyFeedback: shouldPlayCopyFeedback)
    }

    /// 只在同一代剪贴板内返回结果；后台处理只能接收已经稳定读取的内存数据。
    static func readStableValue<T>(
        from pasteboard: NSPasteboard,
        expectedChange: Int,
        read: () -> T?
    ) -> T? {
        guard pasteboard.changeCount == expectedChange else { return nil }
        let result = read()
        guard pasteboard.changeCount == expectedChange else { return nil }
        return result
    }

    private enum CapturedContent: Sendable {
        case filePaths([String])
        case webURLs([URL])
        case payload(image: Data?, html: Data?, sourceURL: URL?, rtf: Data?, fallback: TextSnapshot?)
    }

    private func processChange(from pb: NSPasteboard, expectedChange: Int, shouldPlayCopyFeedback: Bool) {
        let capturedAt = Date()
        let captured = Self.readStableValue(from: pb, expectedChange: expectedChange) {
            () -> (String?, Bool, CapturedContent)? in
            guard let types = pb.types, !types.isEmpty,
                  !Self.shouldSkipChange(bundleID: nil, pasteboardTypes: types) else { return nil }
            let filterSource = resolveSourceApp(for: pb)
            guard !Self.shouldSkipChange(bundleID: filterSource.bundleID, pasteboardTypes: types) else { return nil }
            let isHandoff = types.contains { $0.rawValue == "com.apple.is-remote-clipboard" }
            // Match Maccy's timing: exclude using the source observed at the change, then
            // attribute from the current frontmost app after the pasteboard payload is read.
            guard let content = captureContent(from: pb) else { return nil }
            let attributionSource = resolveSourceApp(for: pb)
            guard !Self.shouldSkipChange(bundleID: attributionSource.bundleID, pasteboardTypes: types) else { return nil }
            return (isHandoff ? nil : attributionSource.name, isHandoff, content)
        }
        guard let (appName, isHandoff, content) = captured else { return }
        if shouldPlayCopyFeedback { SoundFeedback.play(Self.copySound) }
        let generation = captureGeneration
        captureQueue.async {
            let item = autoreleasepool {
                var item = Self.shared.prepare(content, appName: appName, isHandoff: isHandoff)
                item?.timestamp = capturedAt
                return item
            }
            guard let item else { return }
            DispatchQueue.main.async {
                let monitor = Self.shared
                guard monitor.captureGeneration == generation else { return }
                monitor.onNewItem?(item)
            }
        }
    }

    private func captureContent(from pb: NSPasteboard) -> CapturedContent? {
        if let paths = Self.explicitFilePaths(from: pb) { return .filePaths(paths) }
        let urls = Self.pastedURLs(from: pb)
        let paths = urls.filter(\.isFileURL).map(\.path)
        if !paths.isEmpty { return .filePaths(paths) }
        let links = urls.filter { $0.scheme == "http" || $0.scheme == "https" }
        if !links.isEmpty { return .webURLs(links) }
        let image = pb.data(forType: .png) ?? pb.data(forType: .tiff)
        let html = pb.data(forType: .html)
        let rtf = pb.data(forType: .rtf)
        let fallback = Self.textSnapshot(from: pb)
        guard image != nil || html != nil || rtf != nil || fallback != nil else { return nil }
        return .payload(image: image, html: html, sourceURL: html == nil ? nil : readChromiumSourceURL(from: pb),
                        rtf: rtf, fallback: fallback)
    }

    /// 只消费不可变快照；串行准备保证大图/HTML 不会被之后的纯文本超车。
    private func prepare(_ content: CapturedContent, appName: String?, isHandoff: Bool) -> ClipboardItem? {
        switch content {
        case .filePaths(let paths):
            return Self.makeFileItem(paths: paths, appName: appName, isHandoff: isHandoff)
        case .webURLs(let urls):
            return ClipboardItem(content: urls.map(\.absoluteString).joined(separator: "\n"), sourceFormat: .text,
                                 tags: ContentTags(isURL: true), appName: appName, isHandoff: isHandoff)
        case let .payload(imageData, htmlData, sourceURL, rtfData, fallback):
            if let imageData, let image = NSImage(data: imageData) {
                guard let path = ImageCacheManager.shared.save(image: image, data: imageData) else {
                    log.error("图片缓存写入失败", event: "monitor.image_cache_write.failed")
                    return nil
                }
                return ClipboardItem(content: path, sourceFormat: .image, appName: appName,
                                     isHandoff: isHandoff, textAnnotation: fallback?.text)
            }
            func plainText() -> ClipboardItem? {
                fallback.flatMap { makeTextItem(from: $0, appName: appName, isHandoff: isHandoff) }
            }
            if let htmlData, let html = String(data: htmlData, encoding: .utf8) {
                return readHTMLData(htmlData, html: html, sourceURL: sourceURL,
                                    appName: appName, isHandoff: isHandoff, plainText: fallback?.text) ?? plainText()
            }
            if let rtfData {
                return readRTFData(rtfData, appName: appName, isHandoff: isHandoff) ?? plainText()
            }
            return plainText()
        }
    }

    // MARK: - 采集前过滤（供 production 与测试共用）

    /// 按通用约定跳过敏感、临时中转与非主动复制的自动生成内容。
    private static let ignoredRawTypeNames: Set<String> = [
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.TransientType",
        "org.nspasteboard.AutoGeneratedType",
    ]

    /// 是否跳过本次剪贴板变化（排除名单内的来源 App，或带敏感标记的 pasteboard）。
    /// `processChange` 只在该判定为 false 时继续采集。
    static func shouldSkipChange(
        bundleID: String?,
        pasteboardTypes: [NSPasteboard.PasteboardType]?
    ) -> Bool {
        if let bundleID {
            let excluded = UserDefaults.standard.stringArray(forKey: UserDefaultsKeys.excludedBundleIDs) ?? []
            if excluded.contains(bundleID) {
                return true
            }
        }

        guard let pasteboardTypes else { return false }
        return pasteboardTypes.contains { ignoredRawTypeNames.contains($0.rawValue) }
    }

    /// 1Password Quick Open 会在 pasteboard 上带自己的类型，据此识别来源。
    static func isOnePasswordPasteboard(_ pasteboardTypes: [NSPasteboard.PasteboardType]?) -> Bool {
        pasteboardTypes?.contains { $0.rawValue == "com.agilebits.onepassword" } ?? false
    }
}
