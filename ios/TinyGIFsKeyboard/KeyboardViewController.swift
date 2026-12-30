import UIKit

final class KeyboardViewController: UIInputViewController {
    static let compactHeightThreshold: CGFloat = 260
    private let statusLabel = UILabel()
    private let searchField = UITextField()
    private let searchRow = UIStackView()
    private let assetStrip = UIStackView()
    private let characterRows = UIStackView()
    private var rootStack: UIStackView!
    private var commandRow: UIStackView!
    private var rootTopConstraint: NSLayoutConstraint!
    private var rootBottomConstraint: NSLayoutConstraint!
    private var searchFieldHeightConstraint: NSLayoutConstraint!
    private var assetStripHeightConstraint: NSLayoutConstraint!
    private var attributionWidthConstraint: NSLayoutConstraint!
    private var characterButtons: [(key: String, button: UIButton)] = []
    private var layer: KeyboardLayer = .letters
    private var isShifted = false
    private var shiftButton: UIButton?
    private var layerButton: UIButton?
    private var searchSession = KeyboardSearchSession()
    private var searchTask: Task<Void, Never>?
    private var copyGeneration = KeyboardCopyGeneration()
    private var compactHeight = false

    /// Test seams for Full Access, KLIPY configuration, search and media downloads.
    var fullAccessProvider: (() -> Bool)?
    var isConfiguredProvider: () -> Bool = { KlipyService.isConfigured }
    var mediaProcessingEnabledProvider: () -> Bool = { KlipyService.isMediaProcessingEnabled }
    var searchPageLoader: (String) async throws -> KlipyPage = { try await KlipyService.search($0, limit: 8) }
    var klipySourceURLProvider: (KlipyGIF) async throws -> URL = { try await KlipyService.localGIFURL(for: $0) }
    var resourceBundle: Bundle = .main

    private var isFullAccessEnabled: Bool { fullAccessProvider?() ?? hasFullAccess }
    private var keyHeight: CGFloat { compactHeight ? 26 : 32 }
    private var rowSpacing: CGFloat { compactHeight ? 2 : 4 }
    private var commandRowSpacing: CGFloat { compactHeight ? 3 : 4 }
    private var assetStripHeight: CGFloat { compactHeight ? 30 : 40 }
    private var rootVerticalInset: CGFloat { compactHeight ? 2 : 4 }
    private var rootSpacing: CGFloat { compactHeight ? 2 : 3 }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildKeyboard()
        refreshFullAccessState()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshFullAccessState()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let shouldCompact = view.bounds.height < Self.compactHeightThreshold
        guard shouldCompact != compactHeight else { return }
        compactHeight = shouldCompact
        applyCompactLayout()
    }

    private func applyCompactLayout() {
        rootStack.spacing = rootSpacing
        rootTopConstraint.constant = rootVerticalInset
        rootBottomConstraint.constant = -rootVerticalInset
        searchFieldHeightConstraint.constant = keyHeight
        assetStripHeightConstraint.constant = assetStripHeight
        assetStrip.spacing = compactHeight ? 3 : 5
        updateKeyHeights(keyHeight)
        characterRows.spacing = rowSpacing
        for case let row as UIStackView in characterRows.arrangedSubviews {
            row.spacing = rowSpacing
        }
        commandRow.spacing = commandRowSpacing
        refreshFullAccessState()
    }

    private func updateKeyHeights(_ height: CGFloat) {
        for button in allButtons(in: view) {
            for constraint in button.constraints where constraint.identifier == "tinyGIFs.keyHeight" {
                constraint.constant = height
            }
        }
    }

    private func allButtons(in view: UIView) -> [UIButton] {
        var buttons: [UIButton] = []
        if let button = view as? UIButton { buttons.append(button) }
        for subview in view.subviews {
            buttons.append(contentsOf: allButtons(in: subview))
        }
        return buttons
    }

    private func setStatus(_ message: String) {
        statusLabel.text = message
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    private func buildKeyboard() {
        view.backgroundColor = UIColor(red: 247 / 255, green: 244 / 255, blue: 238 / 255, alpha: 1)
        let root = UIStackView()
        root.axis = .vertical
        root.spacing = rootSpacing
        root.accessibilityIdentifier = "tiny-gifs.keyboard.root"
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        rootStack = root
        rootTopConstraint = root.topAnchor.constraint(equalTo: view.topAnchor, constant: rootVerticalInset)
        rootBottomConstraint = root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -rootVerticalInset)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            rootTopConstraint,
            rootBottomConstraint
        ])

        let header = UIStackView()
        header.axis = .horizontal
        header.spacing = 6
        header.heightAnchor.constraint(equalToConstant: 17).isActive = true
        let brand = UILabel()
        brand.text = "#tiny-gifs"
        brand.font = .systemFont(ofSize: 14, weight: .black)
        brand.setContentHuggingPriority(.required, for: .horizontal)
        header.addArrangedSubview(brand)
        statusLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        statusLabel.textAlignment = .right
        statusLabel.numberOfLines = 1
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.75
        statusLabel.accessibilityIdentifier = "tiny-gifs.keyboard.status"
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        header.addArrangedSubview(statusLabel)
        let attribution = UILabel()
        attribution.text = "Powered by KLIPY"
        attribution.font = .systemFont(ofSize: 9, weight: .semibold)
        attribution.textAlignment = .right
        attribution.accessibilityLabel = "Powered by KLIPY"
        attribution.isAccessibilityElement = true
        attribution.adjustsFontSizeToFitWidth = true
        attribution.minimumScaleFactor = 0.7
        attribution.setContentHuggingPriority(.required, for: .horizontal)
        attribution.setContentCompressionResistancePriority(.required, for: .horizontal)
        header.addArrangedSubview(attribution)
        attributionWidthConstraint = attribution.widthAnchor.constraint(equalToConstant: 84)
        attributionWidthConstraint.isActive = true
        root.addArrangedSubview(header)

        searchRow.axis = .horizontal
        searchRow.spacing = 6
        searchField.placeholder = "Search KLIPY"
        searchField.borderStyle = .roundedRect
        searchField.autocorrectionType = .no
        searchField.autocapitalizationType = .none
        searchField.returnKeyType = .search
        searchField.accessibilityLabel = "Search KLIPY"
        searchField.accessibilityIdentifier = "tiny-gifs.keyboard.search"
        searchField.accessibilityHint = "Requires Full Access to search KLIPY."
        searchField.addTarget(self, action: #selector(searchReturn(_:)), for: .editingDidEndOnExit)
        searchFieldHeightConstraint = searchField.heightAnchor.constraint(equalToConstant: keyHeight)
        searchFieldHeightConstraint.isActive = true
        let searchButton = key("Search", height: keyHeight) { [weak self, weak searchField] in
            self?.searchKlipy(searchField?.text ?? "")
        }
        searchButton.accessibilityIdentifier = "tiny-gifs.keyboard.searchButton"
        searchButton.accessibilityHint = "Requires Full Access to search KLIPY."
        searchRow.addArrangedSubview(searchField)
        searchRow.addArrangedSubview(searchButton)
        root.addArrangedSubview(searchRow)

        assetStrip.axis = .horizontal
        assetStrip.distribution = .fillEqually
        assetStrip.spacing = 5
        assetStrip.accessibilityIdentifier = "tiny-gifs.keyboard.strip"
        assetStripHeightConstraint = assetStrip.heightAnchor.constraint(equalToConstant: assetStripHeight)
        assetStripHeightConstraint.isActive = true
        root.addArrangedSubview(assetStrip)
        showStarterReactions()

        characterRows.axis = .vertical
        characterRows.spacing = rowSpacing
        characterRows.distribution = .fillEqually
        characterRows.accessibilityIdentifier = "tiny-gifs.keyboard.keys"
        root.addArrangedSubview(characterRows)
        renderCharacterRows()

        commandRow = makeCommandRow()
        commandRow.accessibilityIdentifier = "tiny-gifs.keyboard.commands"
        root.addArrangedSubview(commandRow)
        updateModifierAppearance()
    }

    private func refreshFullAccessState() {
        let granted = isFullAccessEnabled
        statusLabel.text = granted ? "Search KLIPY or tap a starter" : "Typing stays local"
        if !granted {
            showStarterReactions()
        }
    }

    private func showStarterReactions() {
        assetStrip.arrangedSubviews.forEach { $0.removeFromSuperview() }
        ReactionCatalog.all.forEach { reaction in
            let button = UIButton(type: .system)
            button.accessibilityLabel = reaction.localizedDescription
            button.layer.cornerRadius = 9
            button.backgroundColor = .white
            if let url = ReactionCatalog.resourceURL(for: reaction, fileExtension: "png", bundle: resourceBundle),
               let image = UIImage(contentsOfFile: url.path) {
                button.setImage(image.withRenderingMode(.alwaysOriginal), for: .normal)
                button.imageView?.contentMode = .scaleAspectFit
            }
            button.addAction(UIAction { [weak self] _ in self?.select(reaction) }, for: .touchUpInside)
            assetStrip.addArrangedSubview(button)
        }
    }

    private func renderCharacterRows() {
        characterRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        characterButtons.removeAll()
        for rowKeys in KeyboardLayout.rows(for: layer) {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = rowSpacing
            row.distribution = .fillEqually
            for character in rowKeys {
                let button = key(
                    KeyboardLayout.character(for: character, layer: layer, shifted: isShifted),
                    height: keyHeight
                ) { [weak self] in
                    self?.insert(character)
                }
                characterButtons.append((character, button))
                row.addArrangedSubview(button)
            }
            characterRows.addArrangedSubview(row)
        }
    }

    private func insert(_ character: String) {
        let text = KeyboardLayout.character(for: character, layer: layer, shifted: isShifted)
        if searchField.isFirstResponder {
            searchField.insertText(text)
        } else {
            textDocumentProxy.insertText(text)
        }
        if layer == .letters, isShifted {
            isShifted = false
            updateCharacterTitles()
            updateModifierAppearance()
        }
    }

    private func deleteBackward() {
        if searchField.isFirstResponder {
            searchField.deleteBackward()
        } else {
            textDocumentProxy.deleteBackward()
        }
    }

    private func insertSpace() {
        if searchField.isFirstResponder {
            searchField.insertText(" ")
        } else {
            textDocumentProxy.insertText(" ")
        }
    }

    private func insertReturn() {
        if searchField.isFirstResponder {
            searchKlipy(searchField.text ?? "")
            searchField.resignFirstResponder()
        } else {
            textDocumentProxy.insertText("\n")
        }
    }

    private func updateCharacterTitles() {
        for (key, button) in characterButtons {
            let title = KeyboardLayout.character(for: key, layer: layer, shifted: isShifted)
            var configuration = button.configuration
            configuration?.title = title
            button.configuration = configuration
            button.accessibilityLabel = title
        }
    }

    private func toggleShift() {
        guard layer == .letters else { return }
        isShifted.toggle()
        updateCharacterTitles()
        updateModifierAppearance()
    }

    private func toggleLayer() {
        layer = layer.next
        isShifted = false
        renderCharacterRows()
        updateModifierAppearance()
    }

    private func updateModifierAppearance() {
        guard let shiftButton else { return }
        shiftButton.isHidden = !layer.showsShift
        setColors(
            background: isShifted ? .systemBlue : .white,
            foreground: isShifted ? .white : .black,
            on: shiftButton
        )
        guard let layerButton else { return }
        var configuration = layerButton.configuration
        configuration?.title = layer.switchKeyTitle
        layerButton.configuration = configuration
        layerButton.accessibilityLabel = "Switch to \(layer.next == .numbers ? "numbers" : layer.next == .symbols ? "symbols" : "letters")"
    }

    private func makeCommandRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = commandRowSpacing
        row.distribution = .fillProportionally
        let globe = key("🌐", height: keyHeight) { [weak self] in self?.advanceToNextInputMode() }
        globe.accessibilityLabel = "Next keyboard"
        globe.accessibilityIdentifier = "tiny-gifs.keyboard.globe"
        let shift = key("⇧", height: keyHeight) { [weak self] in self?.toggleShift() }
        shift.accessibilityLabel = "Shift"
        shiftButton = shift
        let layerKey = key(layer.switchKeyTitle, height: keyHeight) { [weak self] in self?.toggleLayer() }
        layerKey.accessibilityIdentifier = "tiny-gifs.keyboard.layer"
        layerButton = layerKey
        let delete = key("⌫", height: keyHeight) { [weak self] in self?.deleteBackward() }
        delete.accessibilityLabel = "Delete"
        let space = key("space", height: keyHeight) { [weak self] in self?.insertSpace() }
        space.accessibilityLabel = "Space"
        space.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let `return` = key("return", height: keyHeight) { [weak self] in self?.insertReturn() }
        `return`.accessibilityLabel = "Return"
        [globe, shift, layerKey, delete, space, `return`].forEach(row.addArrangedSubview)
        return row
    }

    private func key(_ title: String, height: CGFloat, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.baseBackgroundColor = .white
        configuration.baseForegroundColor = .black
        configuration.cornerStyle = .medium
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .systemFont(ofSize: 15, weight: .medium)
            return outgoing
        }
        button.configuration = configuration
        button.accessibilityLabel = title
        let heightConstraint = button.heightAnchor.constraint(equalToConstant: height)
        heightConstraint.identifier = "tinyGIFs.keyHeight"
        heightConstraint.isActive = true
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func setColors(background: UIColor, foreground: UIColor, on button: UIButton) {
        var configuration = button.configuration
        configuration?.baseBackgroundColor = background
        configuration?.baseForegroundColor = foreground
        button.configuration = configuration
    }

    private func select(_ reaction: Reaction) {
        switch KeyboardReactionAction.selecting(reaction, hasFullAccess: isFullAccessEnabled) {
        case .copyLocalGIF(let reaction):
            guard let url = ReactionCatalog.resourceURL(
                for: reaction,
                fileExtension: "gif",
                bundle: resourceBundle
            ) else {
                setStatus("Local GIF unavailable")
                return
            }
            copyNormalizedGIF(
                sourceURL: url,
                identifier: reaction.id,
                copy: copyGeneration.begin()
            )
        case .explainFullAccess:
            setStatus("Turn on Full Access to copy. Typing stays local.")
        }
    }

    @objc private func searchReturn(_ sender: UITextField) { searchKlipy(sender.text ?? "") }

    private func searchKlipy(_ query: String) {
        searchTask?.cancel()
        searchTask = nil
        let search = searchSession.submit(query)
        guard isFullAccessEnabled else {
            setStatus("Full Access enables KLIPY search. Typing stays local.")
            return
        }
        guard isConfiguredProvider() else {
            setStatus("GIF search is not available yet.")
            return
        }
        guard let search else {
            showStarterReactions()
            setStatus("Type a search and tap Search")
            return
        }
        setStatus("Searching KLIPY…")
        let loader = searchPageLoader
        searchTask = Task { [weak self] in
            do {
                let page = try await loader(query)
                await MainActor.run {
                    guard let self, !Task.isCancelled, self.searchSession.isCurrent(search) else { return }
                    self.searchTask = nil
                    self.showKlipy(page.items)
                }
            } catch {
                await MainActor.run {
                    guard let self, !Task.isCancelled, self.searchSession.isCurrent(search) else { return }
                    self.searchTask = nil
                    self.showStarterReactions()
                    self.setStatus("KLIPY is unavailable. Try again.")
                }
            }
        }
    }

    @MainActor private func showKlipy(_ gifs: [KlipyGIF]) {
        guard !gifs.isEmpty else {
            showStarterReactions()
            setStatus("No GIFs found — try another search")
            return
        }
        assetStrip.arrangedSubviews.forEach { $0.removeFromSuperview() }
        gifs.forEach { gif in
            let button = UIButton(type: .system)
            button.accessibilityLabel = gif.title.isEmpty ? "KLIPY GIF" : gif.title
            button.layer.cornerRadius = 9
            button.backgroundColor = .white
            Task { [weak button] in
                guard let button,
                      let (data, _) = try? await URLSession.shared.data(from: gif.tinyPreviewURL),
                      let image = UIImage(data: data) else { return }
                await MainActor.run {
                    button.setImage(image.withRenderingMode(.alwaysOriginal), for: .normal)
                    button.imageView?.contentMode = .scaleAspectFit
                }
            }
            button.addAction(UIAction { [weak self] _ in self?.copyKlipy(gif) }, for: .touchUpInside)
            assetStrip.addArrangedSubview(button)
        }
        setStatus("Powered By KLIPY — tap to copy")
    }

    private func copyKlipy(_ gif: KlipyGIF) {
        guard isFullAccessEnabled else {
            setStatus("Turn on Full Access to copy. Typing stays local.")
            return
        }
        guard mediaProcessingEnabledProvider() else {
            setStatus("GIF sharing is not available yet")
            return
        }
        let copy = copyGeneration.begin()
        let sourceProvider = klipySourceURLProvider
        setStatus("Preparing GIF…")
        Task { [weak self] in
            do {
                let sourceURL = try await sourceProvider(gif)
                await MainActor.run {
                    self?.copyNormalizedGIF(
                        sourceURL: sourceURL,
                        identifier: "klipy-" + gif.id,
                        alreadyPreparing: true,
                        copy: copy
                    )
                }
            } catch {
                await MainActor.run {
                    guard let self, self.copyGeneration.isCurrent(copy) else { return }
                    self.setStatus("Couldn’t copy that GIF")
                }
            }
        }
    }

    private func copyNormalizedGIF(
        sourceURL: URL,
        identifier: String,
        alreadyPreparing: Bool = false,
        copy: UInt
    ) {
        if !alreadyPreparing { setStatus("Preparing GIF…") }
        Task { [weak self] in
            defer { if alreadyPreparing { try? FileManager.default.removeItem(at: sourceURL) } }
            do {
                let normalizedURL = try await Task.detached(priority: .userInitiated) {
                    try TinyGIFAttachmentRenderer.render(sourceURL: sourceURL, identifier: identifier)
                }.value
                let data = try Data(contentsOf: normalizedURL)
                await MainActor.run {
                    guard let self, self.copyGeneration.isCurrent(copy) else { return }
                    UIPasteboard.general.setData(data, forPasteboardType: "com.compuserve.gif")
                    self.setStatus("Copied — paste in the conversation ✓")
                }
            } catch {
                await MainActor.run {
                    guard let self, self.copyGeneration.isCurrent(copy) else { return }
                    self.setStatus("Couldn’t copy that GIF")
                }
            }
        }
    }
}
