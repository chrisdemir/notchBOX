import AppKit
import QuickLookThumbnailing
import SwiftUI

struct ShelfView: View {
    @ObservedObject var model: AppModel
    let expanded: Bool

    var body: some View {
        if expanded { expandedShelf } else { compactShelf }
    }

    private var expandedShelf: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.shelf.items.isEmpty ? String(localized: "shelf_hint") : String(format: String(localized: "shelf_count_short"), model.shelf.items.count))
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.white.opacity(0.4))
                Spacer()
                if model.settings.module(.screenshots).isEnabled {
                    Menu {
                        Button("Bereich aufnehmen") { model.captureScreenshot(.area) }
                        Button("Fenster aufnehmen") { model.captureScreenshot(.window) }
                        Button("Bildschirm aufnehmen") { model.captureScreenshot(.display) }
                    } label: {
                        Image(systemName: "camera.viewfinder")
                            .frame(width: 22, height: 22)
                    }
                    .menuStyle(.borderlessButton)
                    .help("Screenshot aufnehmen")
                    .accessibilityLabel("Screenshot aufnehmen")
                }
                Button { model.chooseFiles() } label: {
                    Label("Datei auswählen", systemImage: "plus")
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(.white.opacity(0.42))
                if !model.shelf.items.isEmpty {
                    Button(String(localized: "clear")) {
                        model.shelf.clear(policy: model.settings.shelfRetention)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(.white.opacity(0.32))
                }
            }

            ZStack {
                if model.isFileDragActive {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(Color.white.opacity(0.035))
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .stroke(
                            Color.white.opacity(0.24),
                            style: StrokeStyle(lineWidth: 1.5, dash: [7, 6])
                        )
                        .transition(.opacity)
                }

                if model.shelf.items.isEmpty {
                    HStack(spacing: 9) {
                        Image(systemName: model.isFileDragActive ? "arrow.down.doc.fill" : "tray")
                            .font(.system(size: 19, weight: .medium))
                        Text(model.isFileDragActive ? "Jetzt loslassen" : "Dateien hier ablegen")
                            .font(.system(size: 12, weight: .medium))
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
                                    .transition(.scale(scale: 0.72).combined(with: .opacity))
                            }
                        }
                        .padding(model.isFileDragActive ? 9 : 0)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(duration: 0.26, bounce: 0.18), value: model.shelf.items.map(\.id))
            .animation(.easeOut(duration: 0.14), value: model.isFileDragActive)
        }
        .foregroundStyle(.white)
    }

    private var compactShelf: some View {
        HStack(spacing: 8) {
            if model.isFileDragActive {
                Spacer()
                Label("Hier ablegen", systemImage: "arrow.down.doc.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.horizontal, 18)
                    .frame(height: 54)
                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5]))
                    }
                Spacer()
            } else if model.shelf.items.isEmpty {
                Spacer()
                if shouldShowClock {
                    ClockModuleView(settings: model.settings.clock)
                } else {
                    Label("Dateien hier ablegen", systemImage: "arrow.down.doc.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.42))
                }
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

    private var shouldShowClock: Bool {
        let module = model.settings.module(.clock)
        return module.isEnabled && module.showInCompact &&
            (model.settings.clock.placement == .compact || model.settings.clock.placement == .everywhere)
    }
}

private struct ClockModuleView: View {
    let settings: ClockSettings
    var body: some View {
        TimelineView(.periodic(from: .now, by: settings.showSeconds ? 1 : 60)) { context in
            VStack(spacing: 2) {
                Text(timeString(context.date))
                    .font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit()
                if settings.showDate {
                    Text(dateString(context.date))
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.42))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(context.date.formatted(date: settings.showDate ? .complete : .omitted, time: .standard))
        }
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = settings.use24HourTime ? Locale(identifier: "de_DE") : Locale(identifier: "en_US")
        formatter.dateFormat = settings.use24HourTime
            ? (settings.showSeconds ? "HH:mm:ss" : "HH:mm")
            : (settings.showSeconds ? "h:mm:ss a" : "h:mm a")
        return formatter.string(from: date)
    }

    private func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = settings.detailedDate ? .full : .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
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
                    .fill(Color.white.opacity(hovering ? 0.09 : 0.055))

                ShelfThumbnail(item: item, cornerRadius: expanded ? 10 : 8)
                    .opacity(item.isAvailable ? 1 : 0.28)

                if expanded, hovering {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.64))
                    HStack(spacing: 6) {
                        actionButton("eye") { QuickLookCoordinator.shared.show(item.url) }
                            .disabled(!item.isAvailable)
                        actionButton("folder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                            .disabled(!item.isAvailable)
                        ShareLink(item: item.url) {
                            actionIcon("square.and.arrow.up")
                        }
                        .buttonStyle(.plain)
                        .disabled(!item.isAvailable)
                        actionButton("xmark") { model.shelf.remove(item, policy: model.settings.shelfRetention) }
                    }
                }
            }
            .frame(width: expanded ? 58 : 46, height: expanded ? 58 : 46)

            Text(item.displayName)
                .font(.system(size: expanded ? 10 : 9, weight: .regular))
                .foregroundStyle(item.isAvailable ? Color.white.opacity(0.66) : Color.white.opacity(0.34))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity)

            if expanded, !item.isAvailable {
                Button("Neu zuordnen") { chooseReplacement() }
                    .buttonStyle(.plain)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.orange.opacity(0.8))
            }
        }
        .padding(expanded ? 6 : 3)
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
        .onDrag {
            model.send(.interactionChanged(false))
            let provider = NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
            provider.registerDataRepresentation(
                forTypeIdentifier: NotchBoxPasteboardTypes.shelfItem.rawValue,
                visibility: .ownProcess
            ) { completion in
                completion(Data(), nil)
                return nil
            }
            return provider
        }
    }

    private func actionButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { actionIcon(icon) }.buttonStyle(.plain)
    }

    private func actionIcon(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 9, weight: .semibold))
            .frame(width: 21, height: 21)
            .background(Color.white.opacity(0.14), in: Circle())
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

private struct ShelfThumbnail: View {
    let item: ShelfItem
    let cornerRadius: CGFloat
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
        .task(id: item.url) {
            guard item.isAvailable else {
                thumbnail = nil
                return
            }
            let request = QLThumbnailGenerator.Request(
                fileAt: item.url,
                size: CGSize(width: 180, height: 180),
                scale: NSScreen.main?.backingScaleFactor ?? 2,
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
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                    Text("Wähle eine Aufnahmeart. Die Notch wird während der Aufnahme automatisch ausgeblendet.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.42))
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        captureButton("Bereich", icon: "viewfinder", mode: .area)
                        captureButton("Fenster", icon: "macwindow", mode: .window)
                        captureButton("Display", icon: "display", mode: .display)
                    }

                    if let url = model.lastScreenshot {
                        HStack(spacing: 10) {
                            Button("Öffnen") { NSWorkspace.shared.open(url) }
                            Button("Im Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            ShareLink(item: url) { Label("Teilen", systemImage: "square.and.arrow.up") }
                            Button("Entfernen") { remove(url) }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.58))
                    }

                    if let error = model.screenshotError {
                        Text(error).font(.caption).foregroundStyle(.red.opacity(0.86))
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
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(.white.opacity(0.42))
                        .frame(width: 54, height: 54)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Screenshot aufnehmen")
                        .font(.system(size: 12, weight: .semibold))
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
                    Image(systemName: "camera.viewfinder").font(.system(size: 28, weight: .light))
                    Text("Noch keine Aufnahme").font(.system(size: 11))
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
                .font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 10).frame(height: 30)
                .background(.white.opacity(0.075), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Screenshot: \(title)")
    }

    private func compactCaptureButton(_ icon: String, _ title: String, _ mode: ScreenshotCaptureMode) -> some View {
        Button { model.captureScreenshot(mode) } label: {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 27, height: 27)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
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

struct ClockExpandedView: View {
    let settings: ClockSettings
    let expanded: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: settings.showSeconds ? 1 : 60)) { context in
            VStack(spacing: expanded ? 10 : 3) {
                Text(time(context.date))
                    .font(.system(size: expanded ? 64 : 20, weight: .medium, design: .rounded))
                    .monospacedDigit()
                if settings.showDate {
                    Text(date(context.date))
                        .font(.system(size: expanded ? 15 : 10, weight: .regular, design: .rounded))
                        .foregroundStyle(.white.opacity(0.44))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.white)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(context.date.formatted(date: .complete, time: .standard))
        }
    }

    private func time(_ value: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = settings.use24HourTime ? Locale(identifier: "de_DE") : Locale(identifier: "en_US")
        formatter.dateFormat = settings.use24HourTime
            ? (settings.showSeconds ? "HH:mm:ss" : "HH:mm")
            : (settings.showSeconds ? "h:mm:ss a" : "h:mm a")
        return formatter.string(from: value)
    }

    private func date(_ value: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = settings.detailedDate ? .full : .long
        return formatter.string(from: value)
    }
}
