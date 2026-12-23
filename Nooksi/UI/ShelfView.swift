import AppKit
import QuickLookThumbnailing
import SwiftUI

struct ShelfView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: AppModel
    @ObservedObject private var clipboard: ClipboardStore
    let expanded: Bool
    @State private var selection = ShelfSection.shelf

    private enum ShelfSection: String, CaseIterable, Identifiable {
        case shelf = "Ablage"
        case clipboard = "Zwischenablage"
        var id: String { rawValue }
    }

    init(model: AppModel, expanded: Bool) {
        self.model = model
        self.expanded = expanded
        _clipboard = ObservedObject(wrappedValue: model.clipboard)
    }

    var body: some View {
        if expanded { expandedShelf } else { compactShelf }
    }

    private var expandedShelf: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 10) {
                NooksiSegments(values: ShelfSection.allCases, selection: $selection, title: { String(localized: String.LocalizationValue($0.rawValue)) })
                    .frame(width: 280)

                Text(sectionSummary)
                    .font(NooksiTypography.content(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(PremiumDesignTokens.tertiaryTextOpacity))
                    .lineLimit(1)
                Spacer()
                if selection == .shelf, model.settings.module(.screenshots).isEnabled {
                    Menu {
                        Button("Bereich aufnehmen") { model.captureScreenshot(.area) }
                        Button("Fenster aufnehmen") { model.captureScreenshot(.window) }
                        Button("Bildschirm aufnehmen") { model.captureScreenshot(.display) }
                    } label: {
                        NooksiSymbol(name: "camera.viewfinder", role: .tertiary, compact: true)
                            .nooksiGlassIconSurface(role: .tertiary, compact: true)
                    }
                    .menuStyle(.borderlessButton)
                    .help("Screenshot aufnehmen")
                    .accessibilityLabel("Screenshot aufnehmen")
                }
                if selection == .shelf {
                    Button { model.chooseFiles() } label: {
                        Label("Datei auswählen", systemImage: "plus")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .font(NooksiTypography.font(size: 10, weight: .regular))
                }
                if selection == .shelf, !model.shelf.items.isEmpty {
                    Button(String(localized: "clear")) {
                        model.shelf.clear(policy: model.settings.shelfRetention)
                    }
                    .buttonStyle(.plain)
                    .font(NooksiTypography.font(size: 10, weight: .regular))
                    .foregroundStyle(.white.opacity(0.32))
                } else if selection == .clipboard, !clipboard.entries.isEmpty {
                    Button(String(localized: "clear")) { clipboard.clear() }
                        .buttonStyle(.plain)
                        .font(NooksiTypography.font(size: 10, weight: .regular))
                        .foregroundStyle(.white.opacity(0.32))
                }
            }

            ZStack {
                if selection == .shelf, model.isFileDragActive {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(PremiumDesignTokens.surface1)
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .stroke(
                            PremiumDesignTokens.interactive.opacity(0.34),
                            style: StrokeStyle(lineWidth: 1.5, dash: [7, 6])
                        )
                        .transition(.opacity)
                }

                if selection == .clipboard {
                    clipboardContent
                } else if model.shelf.items.isEmpty {
                    HStack(spacing: 9) {
                        Image(systemName: model.isFileDragActive ? "arrow.down.doc.fill" : "tray")
                            .font(NooksiTypography.font(size: 19, weight: .medium))
                        Text(model.isFileDragActive ? "Jetzt loslassen" : "Dateien hier ablegen")
                            .font(NooksiTypography.font(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(model.isFileDragActive ? 0.72 : 0.34))
                } else {
                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 96, maximum: 112), spacing: 8)],
                            alignment: .leading,
                            spacing: 8
                        ) {
                            ForEach(model.shelf.items) { item in
                                ShelfItemView(model: model, item: item, expanded: true)
                                    .transition(.opacity.combined(with: .offset(y: -4)))
                            }
                        }
                        .padding(model.isFileDragActive ? 9 : 0)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : NooksiMotion.content, value: model.shelf.items.map(\.id))
            .animation(reduceMotion ? nil : NooksiMotion.content, value: model.isFileDragActive)
        }
        .foregroundStyle(.white)
    }

    private var sectionSummary: String {
        switch selection {
        case .shelf:
            model.shelf.items.isEmpty
                ? String(localized: "shelf_hint")
                : String(format: String(localized: "shelf_count_short"), model.shelf.items.count)
        case .clipboard:
            clipboard.entries.isEmpty ? "Lokal und privat" : "\(clipboard.entries.count) von 25"
        }
    }

    @ViewBuilder private var clipboardContent: some View {
        if !model.settings.clipboardHistoryEnabled {
            VStack(spacing: 10) {
                Image(systemName: "clipboard")
                    .font(NooksiTypography.font(size: 24, weight: .medium))
                    .foregroundStyle(PremiumDesignTokens.interactive)
                Text("Zwischenablage-Verlauf aktivieren")
                    .font(NooksiTypography.font(size: 13, weight: .semibold, design: .rounded))
                Text("Bis zu 25 Einträge bleiben nur auf diesem Mac. Vertrauliche Inhalte werden ignoriert.")
                    .font(NooksiTypography.content(size: 10.5))
                    .foregroundStyle(.white.opacity(0.45))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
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
            .foregroundStyle(.white.opacity(0.38))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 108, maximum: 132), spacing: 8)],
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

    private var compactShelf: some View {
        HStack(spacing: 8) {
            if model.isFileDragActive {
                Spacer()
                Label("Hier ablegen", systemImage: "arrow.down.doc.fill")
                    .font(NooksiTypography.font(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.horizontal, 18)
                    .frame(height: 54)
                    .background(PremiumDesignTokens.surface1, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(PremiumDesignTokens.interactive.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                    }
                Spacer()
            } else if model.shelf.items.isEmpty {
                Spacer()
                Label("Dateien hier ablegen", systemImage: "arrow.down.doc.fill")
                    .font(NooksiTypography.font(size: 12, weight: .medium))
                Spacer()
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 7) {
                        ForEach(model.shelf.items) { item in
                            ShelfItemView(model: model, item: item, expanded: false)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .foregroundStyle(.white)
    }

}


private struct ShelfItemView: View {
    @ObservedObject var model: AppModel
    let item: ShelfItem
    let expanded: Bool
    @State private var hovering = false

    var body: some View {
        VStack(spacing: expanded ? 5 : 3) {
            ZStack {
                RoundedRectangle(cornerRadius: expanded ? 12 : 9, style: .continuous)
                    .fill(hovering ? PremiumDesignTokens.surface2 : PremiumDesignTokens.surface1)

                ShelfThumbnail(item: item, cornerRadius: expanded ? 10 : 8, scale: model.currentDisplayScale)
                    .opacity(item.isAvailable ? 1 : 0.28)

            }
            .frame(width: expanded ? 58 : 46, height: expanded ? 58 : 46)
            .overlay {
                ShelfFileDragSurface(url: item.url, available: item.isAvailable) { active in
                    model.send(.interactionChanged(active))
                }
            }

            if expanded {
                HStack(spacing: 6) {
                    actionButton("eye") { QuickLookCoordinator.shared.show(item.url) }
                    actionButton("folder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                }
                .disabled(!item.isAvailable)
            }

            Text(item.displayName)
                .font(NooksiTypography.content(size: expanded ? 10.5 : 9.5))
                .foregroundStyle(item.isAvailable ? Color.white.opacity(0.66) : Color.white.opacity(0.34))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity)
                .overlay {
                    ShelfFileDragSurface(url: item.url, available: item.isAvailable) { active in
                        model.send(.interactionChanged(active))
                    }
                }

            if expanded, !item.isAvailable {
                Button("Neu zuordnen") { chooseReplacement() }
                    .buttonStyle(.plain)
                    .font(NooksiTypography.font(size: 9, weight: .medium))
                    .foregroundStyle(.orange.opacity(0.8))
            }
        }
        .padding(expanded ? 6 : 3)
        .background(hovering && expanded ? PremiumDesignTokens.surface1 : Color.clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            if hovering && expanded {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(PremiumDesignTokens.hairline, lineWidth: 0.5)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onHover { hovering = $0 }
        .help(item.displayName)
        .focusable(expanded)
        .onKeyPress(.space) {
            guard expanded, item.isAvailable else { return .ignored }
            QuickLookCoordinator.shared.show(item.url)
            return .handled
        }
        .onTapGesture(count: 2) { if item.isAvailable { NSWorkspace.shared.open(item.url) } }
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

    private func actionButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            NooksiSymbol(name: icon, role: .tertiary, compact: true)
        }
        .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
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
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(hovering ? PremiumDesignTokens.surface2 : PremiumDesignTokens.surface1)
                preview
                    .padding(8)
                if hovering {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.68))
                    HStack(spacing: 6) {
                        miniButton(entry.isPinned ? "pin.slash.fill" : "pin.fill") {
                            model.clipboard.togglePinned(entry)
                        }
                        miniButton("doc.on.doc.fill") { model.copyClipboardEntry(entry) }
                        miniButton("tray.and.arrow.down.fill") { model.addClipboardEntryToShelf(entry) }
                        miniButton("xmark") { model.clipboard.remove(entry) }
                    }
                }
            }
            .frame(height: 64)

            HStack(spacing: 4) {
                Image(systemName: kindSymbol)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(PremiumDesignTokens.interactive)
                Text(kindLabel)
                    .font(NooksiTypography.font(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.38))
                if entry.isPinned {
                    Image(systemName: "pin.fill")
                        .font(NooksiTypography.font(size: 7, weight: .bold))
                        .foregroundStyle(PremiumDesignTokens.interactive)
                }
                Text(entry.title)
                    .font(NooksiTypography.content(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.64))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(6)
        .background(hovering ? PremiumDesignTokens.surface1 : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(hovering ? PremiumDesignTokens.interactive.opacity(0.22) : PremiumDesignTokens.hairline, lineWidth: 0.5)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                        .font(NooksiTypography.content(size: 9.5))
                        .foregroundStyle(.white.opacity(0.46))
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Text(entry.text ?? "")
                    .font(NooksiTypography.content(size: 10.5))
                    .foregroundStyle(.white.opacity(0.68))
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
                    .foregroundStyle(.white.opacity(0.4))
            }
        case .files:
            HStack(spacing: 7) {
                Image(systemName: entry.fileURLs.count > 1 ? "doc.on.doc.fill" : "doc.fill")
                    .font(NooksiTypography.font(size: 21))
                    .foregroundStyle(PremiumDesignTokens.interactive)
                Text(entry.fileURLs.count == 1 ? entry.fileURLs[0].pathExtension.uppercased() : "\(entry.fileURLs.count)")
                    .font(NooksiTypography.font(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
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
        case .text: linkURL == nil ? "TEXT" : "LINK"
        case .image: "IMAGE"
        case .files: entry.fileURLs.count == 1 ? "FILE" : "FILES"
        }
    }

    private var kindSymbol: String {
        switch entry.kind {
        case .text: linkURL == nil ? "text.alignleft" : "link"
        case .image: "photo"
        case .files: entry.fileURLs.count == 1 ? "doc" : "doc.on.doc"
        }
    }

    private func miniButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            NooksiSymbol(name: symbol, role: .tertiary, compact: true)
        }
        .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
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
                        .padding(proxy.size.width * 0.18)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .background(Color.white.opacity(0.035))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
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
        }
    }
}

struct ScreenshotModuleView: View {
    @ObservedObject var model: AppModel
    let expanded: Bool

    var body: some View {
        if expanded {
            HStack(spacing: 18) {
                screenshotPreview

                VStack(alignment: .leading, spacing: 12) {
                    Text("Screenshot")
                        .font(NooksiTypography.font(size: 18, weight: .semibold, design: .rounded))
                    Text("Wähle eine Aufnahmeart. Die Notch wird während der Aufnahme automatisch ausgeblendet.")
                        .font(NooksiTypography.font(size: 11))
                        .foregroundStyle(PremiumDesignTokens.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    GlassEffectContainer(spacing: NooksiControlTokens.controlSpacing) {
                        HStack(spacing: NooksiControlTokens.controlSpacing) {
                            captureButton("Bereich", icon: "viewfinder", mode: .area)
                            captureButton("Fenster", icon: "macwindow", mode: .window)
                            captureButton("Display", icon: "display", mode: .display)
                        }
                    }

                    if let url = model.lastScreenshot {
                        GlassEffectContainer(spacing: NooksiControlTokens.compactControlSpacing) {
                            HStack(spacing: NooksiControlTokens.compactControlSpacing) {
                                Button("Öffnen") { NSWorkspace.shared.open(url) }
                                Button("Im Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                ShareLink(item: url) { Label("Teilen", systemImage: "square.and.arrow.up") }
                                Button("Entfernen") { remove(url) }
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                        }
                        .font(NooksiTypography.font(size: 10, weight: .medium))
                    }

                    if let error = model.screenshotError {
                        Text(error).font(NooksiTypography.font(.caption)).foregroundStyle(.red.opacity(0.86))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            HStack(spacing: 10) {
                if let url = model.lastScreenshot, let image = NSImage(contentsOf: url) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 54, height: 54)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    Image(systemName: "camera.viewfinder")
                        .font(NooksiTypography.font(size: 20, weight: .light))
                        .foregroundStyle(PremiumDesignTokens.secondary)
                        .frame(width: 54, height: 54)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Screenshot aufnehmen")
                        .font(NooksiTypography.font(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.82))
                    HStack(spacing: 8) {
                        compactCaptureButton("viewfinder", "Bereich", .area)
                        compactCaptureButton("macwindow", "Fenster", .window)
                        compactCaptureButton("display", "Display", .display)
                    }
                }
                Spacer(minLength: 0)
            }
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
                    .frame(width: 230, height: 144)
                    .clipped()
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "camera.viewfinder").font(NooksiTypography.font(size: 28, weight: .light))
                    Text("Noch keine Aufnahme").font(NooksiTypography.font(size: 11))
                }.foregroundStyle(.white.opacity(0.32))
            }
        }
        .frame(width: 230, height: 144)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        }
    }

    private func captureButton(_ title: String, icon: String, mode: ScreenshotCaptureMode) -> some View {
        Button { model.captureScreenshot(mode) } label: {
            Label(title, systemImage: icon)
                .font(NooksiTypography.font(size: 10, weight: .medium))
                .padding(.horizontal, 10).frame(height: 30)
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .accessibilityLabel("Screenshot: \(title)")
    }

    private func compactCaptureButton(_ icon: String, _ title: String, _ mode: ScreenshotCaptureMode) -> some View {
        Button { model.captureScreenshot(mode) } label: {
            NooksiSymbol(name: icon, role: .tertiary, compact: true)
        }
        .buttonStyle(NooksiGlassIconButtonStyle(role: .tertiary, compact: true))
        .help(title)
        .accessibilityLabel("Screenshot: \(title)")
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
    let url: URL
    let available: Bool
    var interactionChanged: (Bool) -> Void

    func makeNSView(context: Context) -> ShelfFileDragView { ShelfFileDragView() }
    func updateNSView(_ view: ShelfFileDragView, context: Context) {
        view.url = available ? url : nil
        view.interactionChanged = interactionChanged
        view.setAccessibilityLabel(url.lastPathComponent)
    }
}

final class ShelfFileDragView: NSView, NSDraggingSource {
    var url: URL?
    var interactionChanged: ((Bool) -> Void)?
    private var downPoint: NSPoint?
    private var dragging = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard url != nil else { return }
        downPoint = convert(event.locationInWindow, from: nil)
        interactionChanged?(true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let url, let downPoint,
              FileManager.default.fileExists(atPath: url.path) else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - downPoint.x, point.y - downPoint.y) >= 4 else { return }
        let item = NSDraggingItem(pasteboardWriter: Self.pasteboardItem(for: url))
        item.setDraggingFrame(bounds, contents: NSWorkspace.shared.icon(forFile: url.path))
        dragging = true
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        guard !dragging else { return }
        downPoint = nil
        interactionChanged?(false)
        if event.clickCount == 2, let url { NSWorkspace.shared.open(url) }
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
