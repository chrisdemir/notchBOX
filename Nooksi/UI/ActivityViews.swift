import AppKit
import SwiftUI

struct ActivityGlanceView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var center: ActivityCenter
    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    let fallback: ActivityDescriptor

    init(model: AppModel, fallback: ActivityDescriptor) {
        self.model = model
        self.fallback = fallback
        _center = ObservedObject(wrappedValue: model.activities)
    }

    var body: some View {
        let activity = center.isManualSelection ? (center.selectedActivity ?? fallback) : (center.active.first(where: { $0.id == fallback.id }) ?? fallback)
        HStack(spacing: 11) {
            artworkOrIcon(activity)
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(activity.title)
                    .font(NooksiTypography.content(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle(activity, at: now))
                    .font(NooksiTypography.content(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(PremiumDesignTokens.secondaryTextOpacity))
                    .lineLimit(1)
                if let progress = activity.displayedProgress(at: now) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(tint(activity.kind))
                        .frame(maxWidth: 150)
                }
            }

            Spacer(minLength: 6)
            if activity.kind == .timer {
                timerControls(activity)
            }
            if activity.kind == .calendar {
                HStack(spacing: 6) {
                    if activity.actions.contains(.joinMeeting) {
                        Button("Beitreten") { model.performActivityAction(.joinMeeting, activity: activity) }
                    }
                    Button("Agenda") { model.send(.openExpanded(.agenda)) }
                }.buttonStyle(NooksiPillButtonStyle())
            }
            if center.active.count > 1 {
                VStack(spacing: 5) {
                    Button { center.selectPrevious() } label: { Image(systemName: "chevron.left") }
                    Button { center.selectNext() } label: { Image(systemName: "chevron.right") }
                }
                .buttonStyle(.plain)
                .font(NooksiTypography.font(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.5))
            }
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 18).onEnded { value in
            if value.translation.width < -24 { center.selectNext() }
            else if value.translation.width > 24 { center.selectPrevious() }
        })
        .focusable()
        .onKeyPress(.leftArrow) { center.selectPrevious(); return .handled }
        .onKeyPress(.rightArrow) { center.selectNext(); return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(activity.title)
        .onReceive(ticker) { date in
            guard activity.kind == .timer, activity.status == .active else { return }
            now = date
        }
    }

    @ViewBuilder private func artworkOrIcon(_ activity: ActivityDescriptor) -> some View {
        if activity.kind == .media, let data = model.media.artworkData, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            ZStack {
                tint(activity.kind).opacity(0.17)
                Image(systemName: activity.symbol)
                    .font(NooksiTypography.font(size: 18, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tint(activity.kind))
            }
        }
    }

    private func subtitle(_ activity: ActivityDescriptor, at date: Date) -> String {
        if let timer = activity.timer {
            if activity.status == .completed { return activity.subtitle }
            return activity.status == .paused
                ? "Pausiert · \(MediaTimeFormatter.string(timer.remaining(at: date)))"
                : MediaTimeFormatter.string(timer.remaining(at: date))
        }
        return activity.subtitle
    }

    private func timerControls(_ activity: ActivityDescriptor) -> some View {
        HStack(spacing: 5) {
            if activity.status != .completed {
                Button { model.toggleTimer(activity.id) } label: {
                    Image(systemName: activity.status == .paused ? "play.fill" : "pause.fill")
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.1), in: Circle())
                }
                Button { model.cancelTimer(activity.id) } label: {
                    Image(systemName: "xmark")
                        .frame(width: 28, height: 28)
                }
            } else {
                Button { model.restartTimer(activity.id) } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.1), in: Circle())
                }
            }
        }
        .buttonStyle(PremiumPressButtonStyle())
        .font(NooksiTypography.font(size: 11, weight: .bold))
    }

    private func tint(_ kind: ActivityKind) -> Color {
        switch kind {
        case .calendar: PremiumDesignTokens.interactive
        case .timer: PremiumDesignTokens.interactive
        case .screenshot: PremiumDesignTokens.interactive
        case .shelf: PremiumDesignTokens.interactive
        case .battery: .green
        case .audioDevice: PremiumDesignTokens.interactive
        case .error: .red
        case .media: PremiumDesignTokens.interactive
        case .system: .white
        }
    }
}

struct ActivityCenterPopover: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var center: ActivityCenter
    @State private var customMinutes = 10.0
    @State private var historyExpanded = false
    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(model: AppModel) {
        self.model = model
        _center = ObservedObject(wrappedValue: model.activities)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Live Activities")
                            .font(NooksiTypography.font(size: 16, weight: .semibold))
                        Text("Timer starten oder laufende Vorgänge steuern")
                            .font(NooksiTypography.font(.caption))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "waveform.path.ecg")
                        .foregroundStyle(PremiumDesignTokens.interactive)
                }

                VStack(alignment: .leading, spacing: 9) {
                    Text("NEUER TIMER")
                        .font(NooksiTypography.font(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 7) {
                        timerPreset(5)
                        timerPreset(15)
                        timerPreset(25)
                    }
                    HStack {
                        Stepper(value: $customMinutes, in: 1...240, step: 1) {
                            Text("\(Int(customMinutes)) Minuten")
                                .monospacedDigit()
                        }
                        Spacer()
                        Button("Starten") { _ = model.startTimer(minutes: customMinutes) }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                }

                if center.active.isEmpty {
                    Label("Keine laufenden Aktivitäten", systemImage: "checkmark.circle")
                        .font(NooksiTypography.font(.callout))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("AKTIV")
                            .font(NooksiTypography.font(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                        ForEach(center.active) { activity in
                            activityRow(activity)
                        }
                    }
                }

                if !center.history.isEmpty {
                    DisclosureGroup("Letzte Aktivitäten", isExpanded: $historyExpanded) {
                        VStack(spacing: 6) {
                            ForEach(center.history) { activity in
                                HStack(spacing: 8) {
                                    Button { model.reopenHistoricalActivity(activity) } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: activity.symbol).frame(width: 18)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(activity.title).lineLimit(1)
                                                Text(activity.updatedAt, style: .relative)
                                                    .font(NooksiTypography.font(.caption2)).foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    Spacer()
                                    Button { center.removeHistory(id: activity.id) } label: {
                                        Image(systemName: "xmark")
                                    }.buttonStyle(.plain)
                                }
                            }
                            Button("Verlauf löschen", role: .destructive) { center.clearHistory() }
                                .font(NooksiTypography.font(.caption))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        .padding(.top, 8)
                    }
                }
            }
            .padding(18)
        }
        .frame(width: 350, height: min(520, 245 + CGFloat(center.active.count + center.history.count) * 38))
        .onReceive(ticker) { date in
            guard center.active.contains(where: { $0.kind == .timer && $0.status == .active }) else { return }
            now = date
        }
    }

    private func timerPreset(_ minutes: Double) -> some View {
        Button("\(Int(minutes)) min") { _ = model.startTimer(minutes: minutes) }
            .buttonStyle(PremiumPressButtonStyle())
            .frame(maxWidth: .infinity)
    }

    private func activityRow(_ activity: ActivityDescriptor) -> some View {
        HStack(spacing: 10) {
            Image(systemName: activity.symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(activity.kind == .error ? .red : PremiumDesignTokens.interactive)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.title).font(NooksiTypography.font(.callout).weight(.medium)).lineLimit(1)
                if let timer = activity.timer {
                    Text(activity.status == .paused ? "Pausiert · \(MediaTimeFormatter.string(timer.remaining(at: now)))" : MediaTimeFormatter.string(timer.remaining(at: now)))
                        .font(NooksiTypography.font(.caption)).foregroundStyle(.secondary).monospacedDigit()
                } else if !activity.subtitle.isEmpty {
                    Text(activity.subtitle).font(NooksiTypography.font(.caption)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if activity.kind == .calendar {
                if activity.actions.contains(.joinMeeting) {
                    Button("Beitreten") { model.performActivityAction(.joinMeeting, activity: activity) }.buttonStyle(.plain)
                }
                Button { model.performActivityAction(.openCalendar, activity: activity) } label: { Image(systemName: "arrow.up.forward.square") }.buttonStyle(.plain).help("Kalender öffnen")
                Button { center.remove(id: activity.id) } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
            } else if activity.kind == .timer, activity.status != .completed {
                Button { model.toggleTimer(activity.id) } label: {
                    Image(systemName: activity.status == .paused ? "play.fill" : "pause.fill")
                }.buttonStyle(.plain)
                Button { model.cancelTimer(activity.id) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
            } else {
                Button { center.remove(id: activity.id, addToHistory: activity.isHistoryEligible) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
            }
        }
        .padding(9)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}
