import Messages
import UIKit
import ImageIO

/// A searchable Messages drawer that sends normalized animated GIF stickers.
final class MessagesViewController: MSMessagesAppViewController, UISearchBarDelegate {
    private let searchBar = UISearchBar()
    private let statusLabel = UILabel()
    private let attribution = UILabel()
    private let retryButton = UIButton(type: .system)
    private let picker = TinyGIFPickerViewController()
    var mediaProcessingEnabledProvider: () -> Bool = { KlipyService.isMediaProcessingEnabled }
    private var sendState = TinyGIFSendState()
    private var sendContext = TinyGIFSendContext()
    private var sendTask: Task<Void, Never>?
    private var pendingConversationKey: String?

    private func setStatus(_ message: String) {
        statusLabel.text = message
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        searchBar.placeholder = "Search KLIPY"
        searchBar.delegate = self
        searchBar.autocapitalizationType = .none
        searchBar.searchBarStyle = .minimal
        searchBar.setBackgroundImage(UIImage(), for: .any, barMetrics: .default)
        searchBar.accessibilityIdentifier = "tiny-gifs.search"
        searchBar.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.text = TinyGIFDrawerLayout.readyStatusMessage
        statusLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        statusLabel.textColor = .secondaryLabel
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.accessibilityIdentifier = "tiny-gifs.status"
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        attribution.text = "Powered by KLIPY"
        attribution.font = .systemFont(ofSize: 10, weight: .semibold)
        attribution.textAlignment = .right
        attribution.accessibilityLabel = "Powered by KLIPY"
        attribution.isAccessibilityElement = true
        attribution.translatesAutoresizingMaskIntoConstraints = false

        var retryConfiguration = UIButton.Configuration.filled()
        retryConfiguration.title = "Retry"
        retryConfiguration.cornerStyle = .capsule
        retryConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 22, bottom: 10, trailing: 22)
        retryButton.configuration = retryConfiguration
        retryButton.accessibilityIdentifier = "tiny-gifs.retry"
        retryButton.accessibilityLabel = "Retry loading GIFs"
        retryButton.isHidden = true
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.addAction(UIAction { [weak self] _ in self?.picker.retry() }, for: .touchUpInside)

        addChild(picker)
        picker.view.translatesAutoresizingMaskIntoConstraints = false
        picker.onSelect = { [weak self] item in self?.send(item) }
        picker.onStatusChange = { [weak self] status in self?.setStatus(status) }
        picker.onRetryAvailabilityChange = { [weak self] available in
            self?.retryButton.isHidden = !available
        }

        // Remove the template storyboard label before installing the real drawer.
        view.subviews.forEach { $0.removeFromSuperview() }
        view.addSubview(searchBar)
        view.addSubview(statusLabel)
        view.addSubview(attribution)
        view.addSubview(picker.view)
        view.addSubview(retryButton)
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        attribution.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 2),
            searchBar.heightAnchor.constraint(equalToConstant: 48),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            statusLabel.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            statusLabel.heightAnchor.constraint(equalToConstant: 18),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: attribution.leadingAnchor, constant: -8),
            attribution.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            attribution.widthAnchor.constraint(equalToConstant: 100),
            attribution.heightAnchor.constraint(equalToConstant: 13),
            attribution.centerYAnchor.constraint(equalTo: statusLabel.centerYAnchor),
            picker.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            picker.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            picker.view.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 2),
            picker.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            retryButton.centerXAnchor.constraint(equalTo: picker.view.centerXAnchor),
            retryButton.centerYAnchor.constraint(equalTo: picker.view.centerYAnchor),
            retryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        picker.didMove(toParent: self)
        picker.loadTrending()
    }

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        cancelPendingSendIfConversationChanged(to: conversation)
        requestPresentationStyle(TinyGIFDrawerLayout.presentationStyle)
        picker.retryIfNeeded()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        picker.search(searchBar.text ?? "")
    }

    func send(_ item: GIFPickerItem) {
        guard mediaProcessingEnabledProvider() else {
            setStatus("GIF sharing is not available yet")
            return
        }
        guard sendState.begin() else { return }
        guard let conversation = activeConversation else {
            sendState.finish()
            setStatus("Open a Messages conversation to send a GIF")
            return
        }
        let token = sendContext.begin()
        pendingConversationKey = conversation.tinyGIFConversationKey
        setStatus("Preparing GIF…")
        let gif = item.gif
        let itemID = item.id
        let description = item.title.isEmpty ? "Tiny animated GIF" : item.title
        sendTask = Task { [weak self, conversation] in
            do {
                let sourceURL = try await KlipyService.localGIFURL(for: gif)
                defer { try? FileManager.default.removeItem(at: sourceURL) }
                try Task.checkCancellation()
                let attachmentURL = try await Task.detached(priority: .userInitiated) {
                    try TinyGIFAttachmentRenderer.render(sourceURL: sourceURL, identifier: "klipy-" + itemID)
                }.value
                guard let self else { return }
                try await TinyGIFMessageSender.send(
                    stickerURL: attachmentURL,
                    localizedDescription: description,
                    conversation: conversation,
                    currentConversation: { [weak self] in self?.activeConversation },
                    isCancelled: { [weak self] in
                        guard let self else { return true }
                        return !self.sendContext.isCurrent(token)
                    }
                )
                self.finishSend(token: token)
                self.setStatus(TinyGIFDrawerLayout.addedStatusMessage)
                if TinyGIFDrawerLayout.shouldDismissToKeyboardAfterSend(succeeded: true) {
                    self.dismiss()
                }
            } catch {
                guard let self, self.sendContext.isCurrent(token) else { return }
                self.finishSend(token: token)
                if error is CancellationError || (error as? TinyGIFSendError) == .conversationChanged {
                    self.setStatus("GIF not sent")
                } else {
                    self.setStatus("Couldn’t send that GIF")
                }
            }
        }
    }

    private func finishSend(token: UInt) {
        guard sendContext.isCurrent(token) else { return }
        sendTask = nil
        pendingConversationKey = nil
        sendState.finish()
    }

    private func cancelPendingSendIfConversationChanged(to conversation: MSConversation) {
        guard sendState.isSending,
              let pendingKey = pendingConversationKey,
              pendingKey != conversation.tinyGIFConversationKey else { return }
        sendContext.invalidate()
        sendTask?.cancel()
        sendTask = nil
        pendingConversationKey = nil
        sendState.finish()
        setStatus("GIF not sent")
    }
}

struct GIFPickerItem: Identifiable, Hashable {
    let id: String
    let title: String
    let url: URL
    let gif: KlipyGIF
}

@MainActor
final class TinyGIFPickerViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var onSelect: ((GIFPickerItem) -> Void)?
    var onStatusChange: ((String) -> Void)?
    var onRetryAvailabilityChange: ((Bool) -> Void)?
    var loadPage: (String?, Int, Int) async throws -> KlipyPage = { query, limit, page in
        if let query {
            return try await KlipyService.search(query, limit: limit, page: page)
        }
        return try await KlipyService.trending(limit: limit, page: page)
    }
    var isConfigured: () -> Bool = { KlipyService.isConfigured }

    private let collectionView: UICollectionView
    private(set) var items: [GIFPickerItem] = []
    private(set) var isRetryAvailable = false
    private let pageSize = 24
    private var activeQuery: String?
    private var paging = TinyGIFPaging()
    private var isLoadingPage = false
    private var canLoadMore = true
    private var requestGeneration = TinyGIFRequestGeneration()
    private var pageTask: Task<Void, Never>?

    init() {
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = TinyGIFDrawerLayout.lineSpacing
        layout.minimumInteritemSpacing = TinyGIFDrawerLayout.interitemSpacing
        layout.sectionInset = TinyGIFDrawerLayout.sectionInsets
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        collectionView.accessibilityIdentifier = "tiny-gifs.grid"
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(GIFPickerCell.self, forCellWithReuseIdentifier: GIFPickerCell.reuseIdentifier)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    func loadTrending() {
        guard isConfigured() else {
            beginUnavailable(message: "GIF browsing is not available yet")
            return
        }
        beginLoading(query: nil, status: "Loading trending GIFs…")
    }

    func search(_ query: String) {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { loadTrending(); return }
        guard isConfigured() else {
            beginUnavailable(message: "GIF browsing is not available yet")
            return
        }
        beginLoading(query: query, status: "Searching KLIPY…")
    }

    func retry() {
        guard isConfigured() else {
            beginUnavailable(message: "GIF browsing is not available yet")
            return
        }
        if let activeQuery {
            beginLoading(query: activeQuery, status: "Searching KLIPY…")
        } else {
            beginLoading(query: nil, status: "Loading trending GIFs…")
        }
    }

    /// Called when the drawer becomes active again; retries only after an error,
    /// never over an empty search result or an in-flight request.
    func retryIfNeeded() {
        guard isRetryAvailable, !isLoadingPage, items.isEmpty else { return }
        retry()
    }

    private func beginLoading(query: String?, status: String) {
        pageTask?.cancel()
        pageTask = nil
        _ = requestGeneration.begin()
        activeQuery = query
        paging.reset()
        canLoadMore = true
        isLoadingPage = false
        showLoading(message: status)
        loadNextPage()
    }

    private func beginUnavailable(message: String, retryAvailable: Bool = false) {
        pageTask?.cancel()
        pageTask = nil
        _ = requestGeneration.begin()
        isLoadingPage = false
        paging.reset()
        canLoadMore = false
        showUnavailable(message: message, retryAvailable: retryAvailable)
    }

    private func showLoading(message: String) {
        onStatusChange?(message)
        items = []
        setRetryAvailable(false)
        collectionView.reloadData()
    }

    private func showUnavailable(message: String, retryAvailable: Bool = false) {
        onStatusChange?(message)
        items = []
        setRetryAvailable(retryAvailable)
        collectionView.reloadData()
    }

    private func setRetryAvailable(_ available: Bool) {
        guard isRetryAvailable != available else { return }
        isRetryAvailable = available
        onRetryAvailabilityChange?(available)
    }

    private func loadNextPage() {
        guard !isLoadingPage, canLoadMore, isConfigured() else { return }
        isLoadingPage = true
        let request = requestGeneration.current
        let query = activeQuery
        let pageNumber = paging.nextPage
        pageTask = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await self.loadPage(query, self.pageSize, pageNumber)
                guard !Task.isCancelled,
                      self.requestGeneration.isCurrent(request) else { return }
                let loaded = page.items.map {
                    GIFPickerItem(id: $0.id, title: $0.title, url: $0.tinyPreviewURL, gif: $0)
                }
                self.pageTask = nil
                self.isLoadingPage = false
                self.paging.advance()
                self.canLoadMore = page.hasNext
                guard !loaded.isEmpty else {
                    if self.items.isEmpty { self.showUnavailable(message: "No GIFs found — try another search") }
                    return
                }
                self.items.append(contentsOf: loaded)
                self.setRetryAvailable(false)
                self.onStatusChange?(TinyGIFDrawerLayout.readyStatusMessage)
                self.collectionView.reloadData()
            } catch {
                guard !Task.isCancelled,
                      self.requestGeneration.isCurrent(request) else { return }
                self.pageTask = nil
                self.isLoadingPage = false
                if self.items.isEmpty {
                    self.showUnavailable(message: "KLIPY is unavailable — try again", retryAvailable: true)
                }
            }
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: GIFPickerCell.reuseIdentifier, for: indexPath) as! GIFPickerCell
        cell.configure(with: items[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(items[indexPath.item])
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let remaining = scrollView.contentSize.height - scrollView.contentOffset.y - scrollView.bounds.height
        if remaining < 180 { loadNextPage() }
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        TinyGIFDrawerLayout.itemSize(containerWidth: collectionView.bounds.width)
    }
}

private final class GIFPickerCell: UICollectionViewCell {
    static let reuseIdentifier = "GIFPickerCell"

    private let imageView = UIImageView()
    private var previewTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .secondarySystemBackground
        contentView.layer.cornerRadius = 12
        contentView.layer.masksToBounds = true

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 4),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -4),
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4)
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func prepareForReuse() {
        super.prepareForReuse()
        previewTask?.cancel()
        previewTask = nil
        imageView.image = nil
    }

    func configure(with item: GIFPickerItem) {
        previewTask?.cancel()
        imageView.image = nil
        previewTask = Task { [weak self] in
            guard let (data, response) = try? await URLSession.shared.data(from: item.url),
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  !Task.isCancelled else { return }
            let image = AnimatedGIFImage.load(data: data)
            guard !Task.isCancelled else { return }
            self?.imageView.image = image
        }
        accessibilityIdentifier = "tiny-gifs.gif.\(item.id)"
        accessibilityLabel = TinyGIFPickerAccessibility.sendLabel(forTitle: item.title)
    }
}

private enum AnimatedGIFImage {
    private static let maximumPreviewFrames = 24
    private static let maximumPreviewPixels: CGFloat = 220

    static func load(data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let frameCount = CGImageSourceGetCount(source)
        guard frameCount > 0 else { return nil }

        let indices = TinyGIFAttachmentRenderer.sampledFrameIndices(
            frameCount: frameCount,
            maximumFrames: min(maximumPreviewFrames, frameCount)
        )
        var frames: [UIImage] = []
        var duration: TimeInterval = 0
        for (outputIndex, index) in indices.enumerated() {
            guard let image = CGImageSourceCreateImageAtIndex(
                source,
                index,
                [kCGImageSourceShouldCache: false] as CFDictionary
            ) else { continue }
            frames.append(downsampled(UIImage(cgImage: image)))
            let nextIndex = outputIndex + 1 < indices.count ? indices[outputIndex + 1] : frameCount
            duration += (index..<nextIndex).reduce(0.0) { $0 + frameDuration(source: source, at: $1) }
        }
        let result = frames.count == 1 ? frames.first : UIImage.animatedImage(with: frames, duration: max(duration, 0.1))
        return result
    }

    private static func downsampled(_ image: UIImage) -> UIImage {
        guard let cgImage = image.cgImage else { return image }
        let longestSide = max(cgImage.width, cgImage.height)
        guard CGFloat(longestSide) > maximumPreviewPixels else { return image }
        let scale = maximumPreviewPixels / CGFloat(longestSide)
        let size = CGSize(
            width: max(1, floor(CGFloat(cgImage.width) * scale)),
            height: max(1, floor(CGFloat(cgImage.height) * scale))
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIImage(cgImage: cgImage).draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static func frameDuration(source: CGImageSource, at index: Int) -> TimeInterval {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else { return 0.1 }
        let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double
        return max(unclamped ?? clamped ?? 0.1, 0.02)
    }
}
