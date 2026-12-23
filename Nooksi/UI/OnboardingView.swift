import AppKit
import ServiceManagement
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onFinish: () -> Void
    @State private var step = 0
    @State private var screenRecordingAllowed = CGPreflightScreenCaptureAccess()
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? PremiumDesignTokens.interactive : Color.white.opacity(0.10))
                        .frame(width: index == step ? 30 : 10, height: 4)
                }
            }
            .animation(reduceMotion ? nil : NooksiMotion.content, value: step)
            .padding(.top, 24)

            Group {
                switch step {
                case 0: welcomeStep
                case 1: demoStep
                default: permissionsStep
                }
            }
            .id(step)
            .transition(.opacity.combined(with: .offset(y: 6)))
            .animation(reduceMotion ? nil : NooksiMotion.content, value: step)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 12) {
                Label("Deine Dateien und Termine bleiben auf deinem Mac.", systemImage: "lock.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if step > 0 {
                    Button("Zurück") { step -= 1 }
                        .buttonStyle(PremiumPressButtonStyle())
                }
                Button(step == 2 ? "Loslegen" : "Weiter") { advance() }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
            .padding(22)
            .background(PremiumDesignTokens.midnightBottom.opacity(0.72))
        }
        .frame(width: 560, height: 570)
        .background(
            LinearGradient(
                colors: [PremiumDesignTokens.midnightTop, PremiumDesignTokens.midnightBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var welcomeStep: some View {
        VStack(spacing: 18) {
            NooksiAppIconView(size: 94)
                .shadow(color: .black.opacity(0.45), radius: 22, y: 12)
            VStack(spacing: 7) {
                Text("Willkommen bei nooksi")
                    .font(NooksiTypography.font(size: 28, weight: .bold))
                Text("Dein privates Command Center direkt an der Notch")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                onboardingFeature("play.fill", "Medien")
                onboardingFeature("tray.full.fill", "Ablage")
                onboardingFeature("calendar", "Agenda")
            }
            Text("Musik steuern, Dinge kurz ablegen und den nächsten Termin im Blick behalten – ohne den aktuellen Kontext zu verlassen.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 410)
                .lineSpacing(2)
        }
        .padding(.horizontal, 34)
    }

    private var demoStep: some View {
        VStack(spacing: 18) {
            VStack(spacing: 5) {
                Text("Ein Griff nach oben. Alles da.")
                    .font(NooksiTypography.font(size: 24, weight: .bold))
                Text("Probiere die Vorschau aus – noch ohne Berechtigungen.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            OnboardingNotchDemo()
            HStack(spacing: 18) {
                demoCallout("1", "Zur Notch bewegen")
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                demoCallout("2", "Kontext sehen")
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                demoCallout("3", "Direkt handeln")
            }
        }
        .padding(.horizontal, 30)
    }

    private var permissionsStep: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 5) {
                    Text("Nur verbinden, was du brauchst")
                        .font(NooksiTypography.font(size: 23, weight: .bold))
                    Text("Jede Freigabe aktiviert genau einen klaren Nutzen.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)

                permissionRow(
                    title: "Screenshots direkt ablegen",
                    subtitle: "Benötigt Bildschirmaufnahme",
                    symbol: "camera.viewfinder",
                    granted: screenRecordingAllowed
                ) {
                    _ = CGRequestScreenCaptureAccess()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(500))
                        screenRecordingAllowed = CGPreflightScreenCaptureAccess()
                    }
                }

                permissionRow(
                    title: "Nächsten Termin sehen",
                    subtitle: "Kalender bleibt ausschließlich lesbar",
                    symbol: "calendar",
                    granted: model.calendar.access == .available
                ) { Task { await model.calendar.requestAccess() } }

                permissionRow(
                    title: "Wetter am aktuellen Ort",
                    subtitle: "Überträgt nur den ungefähren Standort an Open-Meteo",
                    symbol: "cloud.sun.fill",
                    granted: WeatherService.isAuthorized(model.weather.authorization)
                ) { model.weather.requestAccess() }

                permissionRow(
                    title: "Medien aus Apps und Browsern steuern",
                    subtitle: "macOS fragt erst beim ersten echten Zugriff",
                    symbol: "play.circle.fill",
                    granted: nil,
                    action: nil
                )

                permissionRow(
                    title: "Nach dem Login bereit sein",
                    subtitle: "Kann jederzeit deaktiviert werden",
                    symbol: "power",
                    granted: loginEnabled,
                    canDisable: true
                ) { setLogin(!loginEnabled) }

                HStack(spacing: 12) {
                    Image(systemName: "clipboard")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PremiumDesignTokens.interactive)
                        .frame(width: 34, height: 34)
                        .background(PremiumDesignTokens.selectedSurface, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Privater Clipboard-Verlauf").font(.system(size: 12.5, weight: .semibold))
                        Text("Opt-in · lokal · maximal 25 Einträge").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { model.settings.clipboardHistoryEnabled },
                        set: { model.settings.clipboardHistoryEnabled = $0 }
                    )).labelsHidden()
                }
                .padding(11)
                .background(PremiumDesignTokens.surface1, in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                if let loginError {
                    Text(loginError).font(.system(size: 11)).foregroundStyle(.red)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
        }
        .scrollIndicators(.hidden)
    }

    private func onboardingFeature(_ symbol: String, _ title: LocalizedStringKey) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(PremiumDesignTokens.surface2, in: Capsule())
            .overlay { Capsule().stroke(PremiumDesignTokens.hairline, lineWidth: 0.5) }
    }

    private func demoCallout(_ number: String, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 5) {
            Text(number)
                .font(NooksiTypography.font(size: 10, weight: .bold))
                .foregroundStyle(PremiumDesignTokens.interactive)
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func advance() {
        if step < 2 { step += 1 }
        else {
            model.settings.hasCompletedOnboarding = true
            onFinish()
        }
    }

    private func permissionRow(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        symbol: String,
        granted: Bool?,
        canDisable: Bool = false,
        action: (() -> Void)?
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(granted == false ? Color.orange : PremiumDesignTokens.interactive)
                .frame(width: 34, height: 34)
                .background((granted == false ? Color.orange : PremiumDesignTokens.interactive).opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if let action {
                Button(granted == true ? "Aktiv" : "Einrichten", action: action)
                    .buttonStyle(PremiumPressButtonStyle())
                    .disabled(granted == true && !canDisable)
            } else {
                Text("Automatisch")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(11)
        .background(PremiumDesignTokens.surface1, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(PremiumDesignTokens.hairline, lineWidth: 0.5) }
    }

    private func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginEnabled = enabled
            loginError = nil
        } catch {
            loginEnabled = SMAppService.mainApp.status == .enabled
            loginError = error.localizedDescription
        }
    }
}

private struct OnboardingNotchDemo: View {
    @State private var selection = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.black)
                if selection == 0 {
                    LinearGradient(
                        colors: [
                            Color.black,
                            Color(red: 0.08, green: 0.16, blue: 0.23),
                            Color(red: 0.20, green: 0.27, blue: 0.31)
                        ],
                        startPoint: .top,
                        endPoint: .bottomTrailing
                    )
                    .transition(.opacity)
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.38),
                            .init(color: .black.opacity(0.28), location: 0.62),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        ForEach(0..<3) { index in
                            Button { selection = index } label: {
                                NooksiSymbol(
                                    name: ["play.fill", "tray.full.fill", "calendar"][index],
                                    role: .navigation,
                                    isActive: selection == index
                                )
                                    .frame(width: 28, height: 28)
                                    .background(selection == index ? PremiumDesignTokens.selectedSurface : .clear, in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(PremiumPressButtonStyle())
                        }
                    }

                    Group {
                        switch selection {
                        case 0:
                            VStack(spacing: 7) {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Night Drive").font(.system(size: 15, weight: .semibold))
                                        Text("Browser · spielt gerade").font(.system(size: 11)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    NooksiSymbol(name: "backward.end.fill", role: .secondary, compact: true)
                                        .nooksiIconSurface(role: .secondary, compact: true)
                                    NooksiSymbol(name: "pause.fill", role: .primary, compact: true)
                                        .nooksiIconSurface(role: .primary, compact: true)
                                    NooksiSymbol(name: "forward.end.fill", role: .secondary, compact: true)
                                        .nooksiIconSurface(role: .secondary, compact: true)
                                }
                                VStack(alignment: .leading, spacing: 5) {
                                    NooksiProgress(
                                        value: 0.62,
                                        tint: Color(red: 0.52, green: 0.66, blue: 0.72)
                                    )
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .nooksiSurface(cornerRadius: 13)
                        case 1:
                            Label("Datei hier ablegen – Original bleibt unverändert", systemImage: "arrow.down.doc.fill")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        default:
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Design Review").font(.system(size: 15, weight: .semibold))
                                    Text("In 10 Minuten · Studio").font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("Beitreten")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(PremiumDesignTokens.interactiveForeground)
                                    .padding(.horizontal, 10).frame(height: 28)
                                    .background(PremiumDesignTokens.interactive, in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .contentTransition(.opacity)
                    .animation(NooksiMotion.content, value: selection)
                }
                .padding(.horizontal, 20)
                .padding(.top, 13)
                .padding(.bottom, 18)
            }
            .frame(width: 440, height: 132)
            .clipShape(NotchShape(radius: 24, shoulderWidth: 14, shoulderDepth: 14, style: .notch))
            .overlay { NotchShape(radius: 24, shoulderWidth: 14, shoulderDepth: 14, style: .notch).stroke(PremiumDesignTokens.hairline, lineWidth: 0.6) }
            .shadow(color: .black.opacity(0.38), radius: 24, y: 12)
        }
    }
}
