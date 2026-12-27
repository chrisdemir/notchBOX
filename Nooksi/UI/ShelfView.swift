import AppKit
import QuickLookThumbnailing
import SwiftUI

struct ShelfView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: AppModel
    @ObservedObject private var clipboard: ClipboardStore
    @State private var selectedItems: Set<UUID> = []

    init(model: AppModel) {
        self.model = model
        _clipboard = ObservedObject(wrappedValue: model.clipboard)
    }

    private var showsClipboard: Bool { model.showsClipboard && !model.isFileDragActive }

    /// Dragging a selected file takes the whole selection along.
    private func dragURLs(for item: ShelfItem) -> [URL] {
        let items = selectedItems.contains(item.id) ? model.shelf.items.filter { selectedItems.contains($0.id) } : [item]
        return items.filter(\.isAvailable).map(\.url)
    }

    private func select(_ item: ShelfItem, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) || modifiers.contains(.shift) {
            if selectedItems.remove(item.id) == nil { selectedItems.insert(item.id) }
        } else {
            selectedItems = selectedItems == [item.id] ? [] : [item.id]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header.frame(height: 26)
            Group {
                if showsClipboard { clipboardContent }
                else if model.shelf.items.isEmpty { emptyShelf }
                else { files }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : NooksiMotion.container, value: model.shelf.items.map(\.id))
            .animation(reduceMotion ? nil : NooksiMotion.container, value: model.isFileDragActive)
        }
        .foregroundStyle(.white)
    }

    private var header: some View {
        HStack(spacing: 4) {
            pageButton("Dateien", isActive: !showsClipboard) { model.showsClipboard = false }
            pageButton("Zwischenablage", isActive: showsClipboard) { model.showsClipboard = true }
            Spacer()
            if showsClipboard {
                if !clipboard.entries.isEmpty { iconButton("trash", label: "Verlauf leeren") { clipboard.clear() } }
            } else {
                if model.shelf.items.count > 1 { dragAll }
                iconButton("plus", label: "Datei auswählen") { model.chooseFiles() }
                if !model.shelf.items.isEmpty {
                    iconButton("trash", label: "Liste leeren – Originaldateien bleiben erhalten") { model.shelf.clear(policy: model.settings.shelfRetention) }
                }
            }
        }
        .padding(.trailing, -6)
    }

    private func pageButton(_ title: LocalizedStringKey, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(NooksiTypography.font(size: 16, weight: .semibold))
                .opacity(isActive ? 1 : 0.42)
                .padding(.trailing, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(PremiumPressButtonStyle())
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func iconButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).quietSymbol() }
            .buttonStyle(NooksiIconButtonStyle(role: .tertiary))
            .help(label)
            .accessibilityLabel(label)
    }

    /// A small pile of the files, which takes all of them along.
    private var dragAll: some View {
        let items = model.shelf.items.filter(\.isAvailable)
        return HStack(spacing: 8) {
            ZStack {
                ForEach(Array(items.prefix(3).enumerated().reversed()), id: \.element.id) { index, item in
                    ShelfThumbnail(item: item, cornerRadius: 4, scale: model.currentDisplayScale)
                        .frame(width: 18, height: 18)
                        .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                        .rotationEffect(.degrees(Double(index) * 9 - 6))
                        .offset(x: CGFloat(index) * 4)
                }
            }
            .frame(width: 28, height: 20, alignment: .leading)
            Text("Alle ziehen").font(NooksiTypography.font(size: 12, weight: .semibold))
        }
        .padding(.horizontal, 11).frame(height: 26)
        .background(Color.white.opacity(0.11), in: Capsule())
        .overlay {
            ShelfFileDragSurface(urls: items.map(\.url), label: String(localized: "Alle ziehen")) { active in
                model.send(.interactionChanged(active))
            }
        }
        .help("Ziehe von hier alle Dateien auf einmal heraus")
    }

    private var emptyShelf: some View {
        let isTarget = model.isFileDragActive
        return VStack(spacing: 8) {
            Image(systemName: isTarget ? "arrow.down.circle.fill" : "square.and.arrow.down")
                .font(.system(size: 26, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .scaleEffect(isTarget && !reduceMotion ? 1.12 : 1)
            Text(isTarget ? "Jetzt loslassen" : "Dateien hierher ziehen")
                .font(NooksiTypography.font(size: 13, weight: .semibold))
        }
        .foregroundStyle(.white.opacity(isTarget ? 1 : 0.62))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { dropGlow(isTarget: isTarget) }
    }

    private func dropGlow(isTarget: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return shape
            .fill(RadialGradient(colors: [.white.opacity(isTarget ? 0.24 : 0.07), .white.opacity(isTarget ? 0.10 : 0.05)], center: .center, startRadius: 0, endRadius: 260))
            .overlay { shape.strokeBorder(.white.opacity(isTarget ? 0.45 : 0), lineWidth: 1) }
    }

    private var files: some View {
        ScrollView {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: IslandLayout.shelfColumns),
                alignment: .leading, spacing: 8
            ) {
                ForEach(model.shelf.items) { item in
                    ShelfItemView(
                        model: model, item: item,
                        isSelected: selectedItems.contains(item.id),
                        dragURLs: dragURLs(for: item),
                        select: { select(item, modifiers: $0) }
                    )
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .background { if model.isFileDragActive { dropGlow(isTarget: true).padding(-6) } }
    }

    @ViewBuilder private var clipboardContent: some View {
        if !model.settings.clipboardHistoryEnabled {
            VStack(spacing: 10) {
                Image(systemName: "clipboard")
                    .font(NooksiTypography.font(size: 24, weight: .medium))
                    .foregroundStyle(PremiumDesignTokens.interactive)
                Text("Zwischenablage-Verlauf aktivieren")
                    .font(NooksiTypography.font(size: 13, weight: .semibold))
                Text("Bis zu 25 Einträge bleiben nur auf diesem Mac. Vertrauliche Inhalte werden ignoriert.")
                    .font(NooksiTypography.content(size: 12))
                    .foregroundStyle(.white.opacity(0.62))
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                Button("Aktivieren") { model.settings.clipboardHistoryEnabled = true }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if clipboard.entries.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "clipboard")
                    .font(NooksiTypography.font(size: 21, weight: .medium))
                Text("Kopiere Text, Bilder oder Dateien")
                    .font(NooksiTypography.font(size: 12, weight: .medium))
                Text("Neue Inhalte erscheinen automatisch hier.")
                    .font(NooksiTypography.font(size: 10))
            }
            .foregroundStyle(.white.opacity(0.55))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: IslandLayout.clipboardColumns),
                    alignment: .leading,
                    spacing: 8
                ) {
                    ForEach(clipboard.entries) { entry in
                        ClipboardItemView(model: model, entry: entry)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct ShelfItemView: View {
    @ObservedObject var model: AppModel
    let item: ShelfItem
    let isSelected: Bool
    let dragURLs: [URL]
    let select: (NSEvent.ModifierFlags) -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 6) {
            ShelfThumbnail(item: item, cornerRadius: 10, scale: model.currentDisplayScale)
                .opacity(item.isAvailable ? 1 : 0.28)
                .frame(width: 72, height: 72)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
            Text(item.displayName)
                .font(NooksiTypography.content(size: 11))
                .foregroundStyle(item.isAvailable ? PremiumDesignTokens.secondary : PremiumDesignTokens.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity)
            if !item.isAvailable {
                Button("Neu zuordnen") { chooseReplacement() }
                    .buttonStyle(.plain)
                    .font(NooksiTypography.font(size: 11, weight: .medium))
                    .foregroundStyle(.orange)
            }
        }
        .padding(7)
        .background(
            isSelected ? Color.white.opacity(0.17) : (hovering ? PremiumDesignTokens.surface2 : .clear),
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
        .overlay {
            if item.isAvailable {
                ShelfFileDragSurface(
                    urls: dragURLs, label: item.displayName, clicked: select,
                    opened: { NSWorkspace.shared.open(item.url) }
                ) { active in model.send(.interactionChanged(active)) }
            }
        }
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { model.shelf.remove(item, policy: model.settings.shelfRetention) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(white: 0.28))
                }
                .buttonStyle(.plain)
                .help("Aus Ablage entfernen").accessibilityLabel("Aus Ablage entfernen")
            }
        }
        .onHover { hovering = $0 }
        .help(item.displayName)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) {
            guard item.isAvailable else { return .ignored }
            QuickLookCoordinator.shared.show(item.url)
            return .handled
        }
        .contextMenu {
            Button("Quick Look") { QuickLookCoordinator.shared.show(item.url) }
            Button("Öffnen") { NSWorkspace.shared.open(item.url) }
            Button("Kopieren") { model.copyShelfItem(item) }
            Button("Pfad kopieren") { model.copyShelfItemPath(item) }
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            ShareLink(item: item.url) { Label("Teilen", systemImage: "square.and.arrow.up") }
            Divider()
            Button("Als ZIP sichern …") { model.archiveShelfItem(item) }
            Divider()
            Button("Aus Ablage entfernen", role: .destructive) {
                model.shelf.remove(item, policy: model.settings.shelfRetention)
            }
        }
    }

    private func chooseReplacement() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "Fehlende Datei neu zuordnen")
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in model.shelf.relink(item, to: url, policy: model.settings.shelfRetention) }
        }
    }
}

private struct ClipboardItemView: View {
    @ObservedObject var model: AppModel
    let entry: ClipboardEntry
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
            HStack(spacing: 4) {
                if hovering {
                    miniButton(entry.isPinned ? "pin.slash.fill" : "pin.fill", label: entry.isPinned ? "Lösen" : "Anheften") { model.clipboard.togglePinned(entry) }
                    miniButton("tray.and.arrow.down.fill", label: "In Ablage übernehmen") { model.addClipboardEntryToShelf(entry) }
                    Spacer(minLength: 0)
                    miniButton("xmark", label: "Aus Verlauf entfernen") { model.clipboard.remove(entry) }
                } else {
                    Image(systemName: entry.isPinned ? "pin.fill" : kindSymbol).font(.system(size: 10, weight: .semibold))
                    Text(kindLabel).font(NooksiTypography.font(size: 11, weight: .medium))
                    Spacer(minLength: 0)
                }
            }
            .foregroundStyle(PremiumDesignTokens.secondary)
            .frame(height: 20)
        }
        .padding(10)
        .frame(height: 96)
        .background(Color.white.opacity(hovering ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(NooksiMotion.press, value: hovering)
        .onHover { hovering = $0 }
        .onTapGesture { model.copyClipboardEntry(entry) }
        .help("Klicken, um erneut zu kopieren")
        .contextMenu {
            Button("Kopieren") { model.copyClipboardEntry(entry) }
            Button(entry.isPinned ? "Lösen" : "Anheften") { model.clipboard.togglePinned(entry) }
            Button("In Ablage übernehmen") { model.addClipboardEntryToShelf(entry) }
            Divider()
            Button("Aus Verlauf entfernen", role: .destructive) { model.clipboard.remove(entry) }
        }
        .onDrag { itemProvider }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Zwischenablage: \(entry.title)")
        .accessibilityHint("Klicken, um den Inhalt erneut zu kopieren")
    }

    @ViewBuilder private var preview: some View {
        switch entry.kind {
        case .text:
            if let linkURL {
                VStack(alignment: .leading, spacing: 5) {
                    Text(linkURL.host ?? linkURL.absoluteString)
                        .font(NooksiTypography.content(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                    Text(entry.text ?? "")
                        .font(NooksiTypography.content(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Text(entry.text ?? "")
                    .font(NooksiTypography.content(size: 12))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        case .image:
            if let url = entry.imageURL, let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: "photo")
                    .font(NooksiTypography.font(size: 21))
                    .foregroundStyle(.white.opacity(0.55))
            }
        case .files:
            HStack(spacing: 7) {
                Image(systemName: entry.fileURLs.count > 1 ? "doc.on.doc.fill" : "doc.fill")
                    .font(NooksiTypography.font(size: 21))
                    .foregroundStyle(PremiumDesignTokens.interactive)
                Text(entry.fileURLs.count == 1 ? entry.fileURLs[0].pathExtension.uppercased() : "\(entry.fileURLs.count)")
                    .font(NooksiTypography.font(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.62))
            }
        }
    }

    private var linkURL: URL? {
        guard entry.kind == .text,
              let value = entry.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: value),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil
        else { return nil }
        return url
    }

    private var kindLabel: String {
        switch entry.kind {
        case .text: linkURL == nil ? String(localized: "Text") : String(localized: "Link")
        case .image: String(localized: "Bild")
        case .files: entry.fileURLs.count == 1 ? String(localized: "Datei") : String(localized: "Dateien")
        }
    }

    private var kindSymbol: String {
        switch entry.kind {
        case .text: linkURL == nil ? "text.alignleft" : "link"
        case .image: "photo"
        case .files: entry.fileURLs.count == 1 ? "doc" : "doc.on.doc"
        }
    }

    private func miniButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 24, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(PremiumPressButtonStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    private var itemProvider: NSItemProvider {
        switch entry.kind {
        case .text:
            NSItemProvider(object: (entry.text ?? "") as NSString)
        case .image:
            entry.imageURL.flatMap(NSItemProvider.init(contentsOf:)) ?? NSItemProvider()
        case .files:
            entry.fileURLs.first.flatMap(NSItemProvider.init(contentsOf:)) ?? NSItemProvider()
        }
    }
}

private struct ShelfThumbnail: View {
    let item: ShelfItem
    let cornerRadius: CGFloat
    let scale: CGFloat
    @State private var thumbnail: NSImage?

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                        .resizable()
                        .scaledToFit()
                        .padding(proxy.size.width * 0.02)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            // Icons bring their own outline; only previews are cropped.
            .clipShape(RoundedRectangle(cornerRadius: thumbnail == nil ? 0 : cornerRadius, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: "\(item.url.path)|\(scale)") {
            guard item.isAvailable else {
                thumbnail = nil
                return
            }
            let request = QLThumbnailGenerator.Request(
                fileAt: item.url,
                size: CGSize(width: 180, height: 180),
                scale: scale,
                representationTypes: [.thumbnail, .lowQualityThumbnail]
            )
            thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
            if let thumbnail { ThumbnailCache.store(thumbnail, for: item.url) }
        }
    }
}

struct ScreenshotModuleView: View {
    @ObservedObject var model: AppModel
    @State private var hasCopied = false

    var body: some View {
        HStack(spacing: 18) {
            screenshotPreview

            VStack(alignment: .leading, spacing: 12) {
                Text("Screenshot")
                    .font(NooksiTypography.font(size: 16, weight: .semibold))
                Text(model.lastScreenshot == nil
                    ? "Wähle eine Aufnahmeart. Die Notch wird während der Aufnahme automatisch ausgeblendet."
                    : "Ziehe die Vorschau direkt in eine andere App.")
                    .font(NooksiTypography.font(size: 11))
                    .foregroundStyle(PremiumDesignTokens.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Group {
                    HStack(spacing: NooksiControlTokens.controlSpacing) {
                        captureButton(icon: "viewfinder", mode: .area)
                        captureButton(icon: "macwindow", mode: .window)
                        captureButton(icon: "display", mode: .display)
                    }
                }

                if let url = model.lastScreenshot {
                    HStack(spacing: NooksiControlTokens.compactControlSpacing) {
                        Group {
                            Button { hasCopied = ScreenshotCaptureService.copyImage(at: url) } label: {
                                Label(hasCopied ? "Kopiert" : "Kopieren", systemImage: hasCopied ? "checkmark" : "doc.on.doc")
                            }
                            Button("Öffnen") { NSWorkspace.shared.open(url) }
                        }
                        .buttonStyle(NooksiPillButtonStyle())
                        Group {
                            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { iconLabel("folder") }
                                .help("Im Finder zeigen").accessibilityLabel("Im Finder zeigen")
                            ShareLink(item: url) { iconLabel("square.and.arrow.up") }
                                .help("Teilen").accessibilityLabel("Teilen")
                            Button { remove(url) } label: { iconLabel("trash") }
                                .help("Entfernen").accessibilityLabel("Entfernen")
                        }
                        .buttonStyle(NooksiIconButtonStyle(role: .tertiary))
                    }
                    .task(id: hasCopied) {
                        guard hasCopied else { return }
                        try? await Task.sleep(for: .seconds(1.6))
                        hasCopied = false
                    }
                    .onChange(of: url) { hasCopied = false }
                }

                if let error = model.screenshotError {
                    Text(error).font(NooksiTypography.font(.caption)).foregroundStyle(.red.opacity(0.86))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var screenshotPreview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.white.opacity(0.045))

            if let url = model.lastScreenshot, let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 200, height: 126)
                    .clipped()
                    .overlay {
                        ShelfFileDragSurface(
                            urls: [url], label: String(localized: "Letzte Aufnahme"),
                            opened: { NSWorkspace.shared.open(url) }
                        ) { active in model.send(.interactionChanged(active)) }
                    }
                    .help("In eine andere App ziehen, Doppelklick öffnet")
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "camera.viewfinder").font(NooksiTypography.font(size: 28, weight: .light))
                    Text("Noch keine Aufnahme").font(NooksiTypography.font(size: 11))
                }.foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(width: 200, height: 126)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func iconLabel(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).quietSymbol()
    }

    private func captureButton(icon: String, mode: ScreenshotCaptureMode) -> some View {
        Button { model.captureScreenshot(mode) } label: {
            Label(mode.title, systemImage: icon)
        }
        .buttonStyle(NooksiPillButtonStyle())
        .accessibilityLabel("Screenshot: \(mode.title)")
    }

    private func remove(_ url: URL) {
        if let item = model.shelf.items.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
            model.shelf.remove(item, policy: model.settings.shelfRetention)
        }
        model.clearLastScreenshot(url)
    }
}


// A real file-URL pasteboard writer works with Finder, upload targets and
// document apps. It advertises a copy, never a move of the user's source file.
struct ShelfFileDragSurface: NSViewRepresentable {
    let urls: [URL]
    let label: String
    var clicked: ((NSEvent.ModifierFlags) -> Void)?
    var opened: (() -> Void)?
    var interactionChanged: (Bool) -> Void

    func makeNSView(context: Context) -> ShelfFileDragView { ShelfFileDragView() }
    func updateNSView(_ view: ShelfFileDragView, context: Context) {
        view.urls = urls
        view.clicked = clicked
        view.opened = opened
        view.interactionChanged = interactionChanged
        view.setAccessibilityLabel(label)
    }
}

final class ShelfFileDragView: NSView, NSDraggingSource {
    var urls: [URL] = []
    var clicked: ((NSEvent.ModifierFlags) -> Void)?
    var opened: (() -> Void)?
    var interactionChanged: ((Bool) -> Void)?
    private var downPoint: NSPoint?
    private var dragging = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downPoint = convert(event.locationInWindow, from: nil)
        interactionChanged?(true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let downPoint else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - downPoint.x, point.y - downPoint.y) >= 4 else { return }
        let available = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !available.isEmpty else { return }
        let items = available.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: Self.pasteboardItem(for: url))
            let preview = ThumbnailCache.image(for: url)
            let image = preview ?? NSWorkspace.shared.icon(forFile: url.path)
            // Slightly fanned out, so several files are recognisable as such.
            item.setDraggingFrame(Self.previewFrame(for: image.size, around: point, index: index), contents: image)
            return item
        }
        dragging = true
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = items.count > 1 ? .pile : .none
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        guard !dragging else { return }
        downPoint = nil
        interactionChanged?(false)
        if event.clickCount == 2 { opened?() }
        else if event.clickCount == 1 { clicked?(event.modifierFlags) }
    }

    static func previewFrame(for size: NSSize, around point: NSPoint, index: Int) -> NSRect {
        let scale = 64 / max(size.width, size.height, 1)
        let fitted = NSSize(width: size.width * scale, height: size.height * scale)
        let offset = CGFloat(min(index, 5)) * 5
        return NSRect(x: point.x - fitted.width / 2 + offset, y: point.y - fitted.height / 2 - offset, width: fitted.width, height: fitted.height)
    }

    static func pasteboardItem(for url: URL) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setData(Data(), forType: NooksiPasteboardTypes.shelfItem)
        return item
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragging = false
        downPoint = nil
        interactionChanged?(false)
    }
}

/// Finished thumbnails, shared between the grid and drag previews.
@MainActor
enum ThumbnailCache {
    private static let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 100
        return cache
    }()
    static func image(for url: URL) -> NSImage? { images.object(forKey: url.path as NSString) }
    static func store(_ image: NSImage, for url: URL) { images.setObject(image, forKey: url.path as NSString) }
}
