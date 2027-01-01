import Combine
import EACBridge
import SwiftUI

// Spotify draws its mini-player above Eevee's hosting view. Keep the
// clearance inside the scrollable list so the last action can scroll past it.
private struct EACPlayerClearance: View {
    var body: some View {
        Section {
            Color.clear
                .frame(height: 112)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct EACCatalogMenu: View {
    let subtitle: String
    let sourceStatus: String
    @Environment(\.openURL) private var openURL

    private func source(_ title: String, icon: String, path: String) -> some View {
        Button {
            if let url = URL(string: "https://github.com/" + path) { openURL(url) }
        } label: {
            Label(title, systemImage: icon)
        }
    }

    var body: some View {
        Menu {
            Section(header: Text(sourceStatus)) {
                source("Р РµР·РµСЂРІ РєР°С‚Р°Р»РѕРіР°", icon: "externaldrive", path: "N1ZElER/EeveeAntiCensor/tree/main/catalog")
            }
            Section(header: Text("РСЃС…РѕРґРЅС‹Рµ РїСЂРѕРµРєС‚С‹")) {
                source("Spotify В· AntiCensor Add-ons", icon: "music.note.list",
                       path: "Kochan29k/spotify-anticensor-addons/tree/main/data")
                source("РЇРЅРґРµРєСЃ РњСѓР·С‹РєР° В· FkCensorData", icon: "music.note",
                       path: "fcensor-data/FkCensorData")
                source("РђСЂС…РёРІ В· Hazzz895", icon: "archivebox",
                       path: "Hazzz895/FckCensorData")
            }
        } label: {
            HStack(spacing: 0) {
                SettingsLabel(title: "РљР°С‚Р°Р»РѕРі", subtitle: subtitle, icon: "music.note.list", color: .purple)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityHint("РџРѕРєР°Р·Р°С‚СЊ РёСЃС‚РѕС‡РЅРёРєРё РєР°С‚Р°Р»РѕРіР°")
    }
}

private struct EACCacheMenu: View {
    private let sizes: [UInt32] = [256, 512, 1024, 2048, 4096]
    @State private var limit: UInt32 = 256
    @State private var bytes: UInt64 = 0
    @State private var tracks: UInt32 = 0
    @State private var reading = true

    private func refresh() {
        reading = true
        EACReadCache { size, used, count in
            limit = size
            bytes = used
            tracks = count
            reading = false
        }
    }

    private func trackCount(_ n: Int) -> String {
        if !(11...14).contains(n % 100) {
            if n % 10 == 1 { return "\(n) С‚СЂРµРє" }
            if (2...4).contains(n % 10) { return "\(n) С‚СЂРµРєР°" }
        }
        return "\(n) С‚СЂРµРєРѕРІ"
    }

    private func option(_ size: UInt32) -> String {
        // Start with 4 MiB per song until a few actual downloads are available.
        let average = tracks >= 5 && bytes > 0 ? Double(bytes) / Double(tracks) : 4 * 1048576.0
        let capacity = Int((Double(size) * 1048576 / average).rounded(.down))
        let label = size < 1024 ? "\(size) РњР‘" : "\(size / 1024) Р“Р‘"
        return "\(label) В· в‰€ \(trackCount(capacity))"
    }

    var body: some View {
        Menu {
            Section(header: Text("Р—Р°РЅСЏС‚Рѕ \(bytes / 1048576) РњР‘ В· \(trackCount(Int(tracks)))")) {
                ForEach(sizes, id: \.self) { size in
                    Button {
                        guard size != limit else { return }
                        EACSetCacheLimit(size)
                        refresh()
                    } label: {
                        if limit == size {
                            Label(option(size), systemImage: "checkmark")
                        } else {
                            Text(option(size))
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 0) {
                SettingsLabel(title: "РљРµС€ Р·Р°РјРµРЅ", subtitle: reading ? "РџРѕРґСЃС‡С‘С‚вЂ¦" : option(limit),
                              icon: "internaldrive.fill", color: .blue)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .disabled(reading)
        .onAppear(perform: refresh)
    }
}

private struct EACOfflineView: View {
    @State private var status = EACOfflineStatus()
    @State private var message = "РџСЂРѕРІРµСЂРєР°вЂ¦"
    @State private var currentID: String?
    @State private var size = "РџРѕРґСЃС‡С‘С‚вЂ¦"
    @State private var measured: UInt32?
    @State private var reading = false
    @State private var measuring = false
    @State private var confirmClear = false
    private let updates = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private func refresh() {
        guard !reading else { return }
        reading = true
        EACReadOffline { snapshot, label, sid in
            reading = false
            status = snapshot
            message = label
            currentID = sid
            // A whole-directory scan is unnecessary for every progress update.
            if !snapshot.running && !measuring && measured != snapshot.revision {
                measuring = true
                EACReadSavedSize { bytes, tracks in
                    let amount = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                    size = "РќР° СѓСЃС‚СЂРѕР№СЃС‚РІРµ В· \(tracks) В· \(amount)"
                    measured = snapshot.revision
                    measuring = false
                }
            }
        }
    }

    private func perform(_ action: EACOfflineAction) {
        EACOfflinePerform(action, currentID)
        refresh()
    }

    private var libraryNote: String {
        if !status.bridge {
            return "Р’ СЌС‚РѕР№ РІРµСЂСЃРёРё Eevee РЅРµС‚ СЃРѕРІРјРµСЃС‚РёРјРѕРіРѕ РёРЅС‚РµСЂС„РµР№СЃР° СЃРїРёСЃРєР° Р·Р°РіСЂСѓР·РѕРє. РЎРѕС…СЂР°РЅРµРЅРёРµ РїСЂРё РїСЂРѕСЃР»СѓС€РёРІР°РЅРёРё СЂР°Р±РѕС‚Р°РµС‚ РѕС‚РґРµР»СЊРЅРѕ."
        }
        if !status.library {
            return "РџСЂРѕРІРµСЂРєР° С‡РёС‚Р°РµС‚ С‚РѕР»СЊРєРѕ СЃРїРёСЃРѕРє СѓР¶Рµ СЃРєР°С‡Р°РЅРЅС‹С… С‚СЂРµРєРѕРІ. Р”Р»СЏ СЃРѕС…СЂР°РЅРµРЅРёСЏ РїСЂРё РїСЂРѕСЃР»СѓС€РёРІР°РЅРёРё Pixie РЅРµ РЅСѓР¶РµРЅ."
        }
        let note = status.idOnly ? "Р”РѕСЃС‚СѓРїРµРЅ С‚РѕР»СЊРєРѕ РїРѕРёСЃРє РїРѕ ID. " : ""
        return note + "РђРІС‚РѕСЃРѕС…СЂР°РЅРµРЅРёРµ РїСЂРѕРІРµСЂСЏРµС‚ РЅРѕРІС‹Рµ Р·Р°РіСЂСѓР·РєРё РїРѕСЃР»Рµ СѓРІРµРґРѕРјР»РµРЅРёСЏ Pixie Рё РїСЂРёРјРµСЂРЅРѕ СЂР°Р· РІ 30 СЃРµРєСѓРЅРґ, РїРѕРєР° Spotify РѕС‚РєСЂС‹С‚. РўСЂРµРєРё РёР· РёСЃРєР»СЋС‡РµРЅРёР№ РїСЂРѕРїСѓСЃРєР°СЋС‚СЃСЏ. РћРіСЂР°РЅРёС‡РµРЅРёРµ Wi-Fi РґРµР№СЃС‚РІСѓРµС‚ С‚РѕР»СЊРєРѕ РЅР° РјР°СЃСЃРѕРІСѓСЋ Р·Р°РіСЂСѓР·РєСѓ."
    }

    var body: some View {
        List {
            Section(header: Text("РќР° СѓСЃС‚СЂРѕР№СЃС‚РІРµ"), footer: Text(
                "РЎРѕС…СЂР°РЅС‘РЅРЅС‹Рµ Р·Р°РјРµРЅС‹ РѕСЃС‚Р°СЋС‚СЃСЏ РїРѕСЃР»Рµ РѕС‡РёСЃС‚РєРё РєРµС€Р°. Р”Р»СЏ РїСЂРѕСЃР»СѓС€РёРІР°РЅРёСЏ Р±РµР· РёРЅС‚РµСЂРЅРµС‚Р° СЃР°Рј С‚СЂРµРє РґРѕР»Р¶РµРЅ Р±С‹С‚СЊ РґРѕСЃС‚СѓРїРµРЅ РѕС„Р»Р°Р№РЅ РІ Spotify."
            )) {
                SettingsLabel(title: "РЎРѕС…СЂР°РЅС‘РЅРЅС‹Рµ Р·Р°РјРµРЅС‹", subtitle: status.running ? "РћР±РЅРѕРІР»РµРЅРёРµвЂ¦" : size,
                              icon: "internaldrive.fill", color: .blue)
                SettingsToggle(title: "РЎРѕС…СЂР°РЅСЏС‚СЊ РїСЂРё РїСЂРѕСЃР»СѓС€РёРІР°РЅРёРё", subtitle: "РџРѕСЃР»Рµ СЃРёРЅС…СЂРѕРЅРёР·Р°С†РёРё, РёР· РєРµС€Р°",
                               icon: "waveform", color: EeveeTheme.accent,
                               isOn: Binding(get: { status.keepPlayed },
                                             set: { perform($0 ? EACKeepPlayedOn : EACKeepPlayedOff) }))
                    .disabled(!status.available || (!status.keepPlayed && !status.enabled))
                Button { perform(EACSaveCurrent) } label: {
                    SettingsLabel(title: status.currentSaved ? "РўРµРєСѓС‰Р°СЏ Р·Р°РјРµРЅР° СЃРѕС…СЂР°РЅРµРЅР°" : "РЎРѕС…СЂР°РЅРёС‚СЊ С‚РµРєСѓС‰СѓСЋ Р·Р°РјРµРЅСѓ",
                                  subtitle: status.currentSaved ? "РќР° СѓСЃС‚СЂРѕР№СЃС‚РІРµ" : "РР· РєРµС€Р° РїР»РµРµСЂР°",
                                  icon: status.currentSaved ? "checkmark.circle.fill" : "arrow.down.circle.fill",
                                  color: EeveeTheme.accent)
                }
                .disabled(currentID == nil || status.running)
            }
            Section(header: Text("Р—Р°РіСЂСѓР·РєРё Spotify"), footer: Text(libraryNote)) {
                if status.library || status.automatic {
                    SettingsToggle(title: "РђРІС‚РѕСЃРѕС…СЂР°РЅРµРЅРёРµ Р·Р°РіСЂСѓР·РѕРє", icon: "arrow.triangle.2.circlepath", color: .green,
                                   isOn: Binding(get: { status.automatic },
                                                 set: { perform($0 ? EACAutoOn : EACAutoOff) }))
                        .disabled(!status.automatic && (!status.enabled || !status.available))
                    SettingsToggle(title: "РўРѕР»СЊРєРѕ РїРѕ Wi-Fi", icon: "wifi", color: .blue,
                                   isOn: Binding(get: { status.wifiOnly },
                                                 set: { perform($0 ? EACWiFiOnly : EACAnyNetwork) }))
                        .disabled(status.running)
                }
                if status.running {
                    Button { perform(EACStopScan) } label: {
                        SettingsLabel(title: "РћСЃС‚Р°РЅРѕРІРёС‚СЊ", icon: "stop.fill", color: .orange)
                    }
                } else if status.bridge && !status.library {
                    Button { perform(EACCheckLibrary) } label: {
                        SettingsLabel(title: "РџСЂРѕРІРµСЂРёС‚СЊ СЃРїРёСЃРѕРє Pixie", subtitle: "Р‘РµР· СЃРєР°С‡РёРІР°РЅРёСЏ С„Р°Р№Р»РѕРІ",
                                      icon: "checkmark.circle", color: .blue)
                    }
                    .disabled(!status.available)
                } else if status.library {
                    Button { perform(EACScanDownloads) } label: {
                        SettingsLabel(title: "РЎРєР°С‡Р°С‚СЊ РґРѕСЃС‚СѓРїРЅС‹Рµ Р·Р°РјРµРЅС‹", icon: "arrow.down.to.line", color: .blue)
                    }
                    .disabled(!status.enabled || !status.available)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(message)
                    if status.total > 0 {
                        if status.running {
                            ProgressView(value: Double(status.checked), total: Double(status.total))
                        }
                        Text("РџСЂРѕРІРµСЂРµРЅРѕ \(status.checked) РёР· \(status.total) В· РЅРѕРІС‹С… \(status.saved) В· РѕС€РёР±РѕРє \(status.failed)")
                            .font(.footnote.monospacedDigit()).foregroundColor(.secondary)
                    }
                }
            }
            Section {
                Button { confirmClear = true } label: {
                    SettingsLabel(title: "РЈРґР°Р»РёС‚СЊ СЃРѕС…СЂР°РЅС‘РЅРЅС‹Рµ Р·Р°РјРµРЅС‹", icon: "trash.fill", color: .red)
                }
                .disabled(!status.available)
                .alert(isPresented: $confirmClear) {
                    Alert(title: Text("РЈРґР°Р»РёС‚СЊ СЃРѕС…СЂР°РЅС‘РЅРЅС‹Рµ Р·Р°РјРµРЅС‹?"),
                          message: Text("РђРІС‚РѕСЃРѕС…СЂР°РЅРµРЅРёРµ РІС‹РєР»СЋС‡РёС‚СЃСЏ. Р—Р°РіСЂСѓР·РєРё Spotify Рё РѕР±С‹С‡РЅС‹Р№ РєРµС€ РѕСЃС‚Р°РЅСѓС‚СЃСЏ."),
                          primaryButton: .destructive(Text("РЈРґР°Р»РёС‚СЊ")) { perform(EACClearSaved) },
                          secondaryButton: .cancel(Text("РћС‚РјРµРЅР°")))
                }
            }
            EACPlayerClearance()
        }
        .eeveeSettingsStyle()
        .onAppear(perform: refresh)
        .onReceive(updates) { _ in refresh() }
    }
}

private struct EACDownloadLabel: View {
    let level: Int
    let detail: String?

    var body: some View {
        let active: Color = level == 1 ? .red : level == 2 ? .yellow : .green
        HStack(spacing: 14) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<4) { index in
                    RoundedRectangle(cornerRadius: 0.8)
                        .fill(index < level ? active : Color.white.opacity(0.27))
                        .frame(width: 3, height: CGFloat(4 + 3 * index))
                }
            }
            .frame(width: 30, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(white: 0.12)))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Р—Р°РіСЂСѓР·РєР° РѕСЂРёРіРёРЅР°Р»Р°вЂ¦")
                if let detail {
                    Text(detail).font(.footnote.monospacedDigit()).foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 2)
    }
}

struct EACStatusView: View {
    @State private var prefetch = "РџСЂРѕРІРµСЂРєР° РѕС‡РµСЂРµРґРёвЂ¦"
    @State private var status = EACStatus(catalogCount: 0, phase: EACWaiting)
    @State private var reading = false
    @State private var detail: String?
    @State private var signal: Int32 = 0
    private static let version = "@EAC_VERSION@"
    @State private var checkingCatalog = false
    @State private var catalogMessage: String?
    @State private var sourceStatus: String?
    @State private var nextSourceRead = Date.distantPast
    @State private var usageEnabled = EACStatisticsEnabled()
    @State private var usageHost: String?
    @State private var checkingRelease = false
    @State private var releaseMessage = "Р РµР»РёР·С‹ GitHub, РІРєР»СЋС‡Р°СЏ Р±РµС‚С‹"
    @State private var available: EACRelease?
    private let updates = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    private var display: (label: String, icon: String, color: Color) {
        if status.phase == EACConflict {
            return ("РЈСЃС‚Р°РЅРѕРІР»РµРЅР° СЃС‚Р°СЂР°СЏ РІРµСЂСЃРёСЏ EAC", "exclamationmark.triangle.fill", .orange)
        }
        if status.phase == EACSpotifyOnly {
            return ("РўРѕР»СЊРєРѕ Р·РІСѓРє Spotify", "music.note", .secondary)
        }
        if status.phase == EACExcluded {
            return ("РўСЂРµРє РІ РёСЃРєР»СЋС‡РµРЅРёСЏС…", "minus.circle", .secondary)
        }
        if status.phase == EACPaused {
            return ("РџР°СѓР·Р°", "pause.fill", .secondary)
        }
        if status.catalogCount < 0 {
            return ("Р‘Р°Р·Р° РЅРµРґРѕСЃС‚СѓРїРЅР°", "exclamationmark.triangle.fill", .orange)
        }
        if status.catalogCount == 0 {
            return ("Р—Р°РіСЂСѓР·РєР° Р±Р°Р·С‹вЂ¦", "arrow.down.circle.fill", .blue)
        }
        switch status.phase {
        case EACReplacing: return ("РџРѕРґРјРµРЅР° Р°РєС‚РёРІРЅР°", "waveform", .green)
        case EACSyncing: return ("РџРѕРёСЃРє СЃРѕРІРїР°РґРµРЅРёСЏ Р·РІСѓРєР°", "waveform", .blue)
        case EACDownloading: return ("РћР¶РёРґР°РЅРёРµ РїРѕРІС‚РѕСЂР°", "clock.arrow.circlepath", .orange)
        case EACDownloadFailed: return ("РћС€РёР±РєР° Р·Р°РіСЂСѓР·РєРё РѕСЂРёРіРёРЅР°Р»Р°", "exclamationmark.triangle.fill", .orange)
        case EACDecodeFailed: return ("РќРµ СѓРґР°Р»РѕСЃСЊ РїСЂРѕС‡РёС‚Р°С‚СЊ Р°СѓРґРёРѕ", "exclamationmark.triangle.fill", .orange)
        case EACUnsupported: return ("РџСЂРѕРІРµСЂСЊ СЃРєРѕСЂРѕСЃС‚СЊ 1Г— Рё Р°СѓРґРёРѕРІС‹С…РѕРґ", "speaker.slash.fill", .orange)
        case EACUnknownTrack: return ("РќРµ СѓРґР°Р»РѕСЃСЊ РѕРїСЂРµРґРµР»РёС‚СЊ С‚СЂРµРє", "questionmark.circle", .secondary)
        case EACMissing: return ("РќРµС‚ С‚РѕС‡РЅРѕРіРѕ СЃРѕРІРїР°РґРµРЅРёСЏ", "music.note", .secondary)
        case EACWaitingAudio: return ("РћР¶РёРґР°РЅРёРµ Р°СѓРґРёРѕСЃРёРіРЅР°Р»Р°", "speaker.wave.2.fill", .secondary)
        default: return ("РћР¶РёРґР°РЅРёРµ РґР°РЅРЅС‹С… РїР»РµРµСЂР°", "music.note", .secondary)
        }
    }

    private func refreshSourceStatus() {
        EACReadCatalogSource { summary, host in
            sourceStatus = summary
            usageHost = host
        }
    }

    private func refresh() {
        guard !reading else { return }
        reading = true
        if Date() >= nextSourceRead {
            nextSourceRead = Date().addingTimeInterval(5)
            refreshSourceStatus()
        }
        EACReadPrefetch { prefetch = $0 }
        EACReadStatus { snapshot, message, strength in
            status = snapshot
            detail = message
            signal = strength
            reading = false
        }
    }

    private func checkCatalog() {
        guard !checkingCatalog else { return }
        checkingCatalog = true
        EACRefreshCatalog { result in
            checkingCatalog = false
            refreshSourceStatus()
            switch result {
            case EACCatalogChecked:
                catalogMessage = "РџСЂРѕРІРµСЂРµРЅРѕ РІ " + DateFormatter.localizedString(
                    from: Date(), dateStyle: .none, timeStyle: .short)
            case EACCatalogPartial:
                catalogMessage = "РћР±РЅРѕРІР»РµРЅРѕ С‡Р°СЃС‚РёС‡РЅРѕ. РџРѕРІС‚РѕСЂРёС‚СЊ"
            default:
                catalogMessage = "РќРµ СѓРґР°Р»РѕСЃСЊ РѕР±РЅРѕРІРёС‚СЊ. РџРѕРІС‚РѕСЂРёС‚СЊ"
            }
            refresh()
        }
    }

    private func checkRelease() {
        guard !checkingRelease else { return }
        checkingRelease = true
        available = nil
        EACRelease.check(installed: Self.version) { result in
            checkingRelease = false
            switch result {
            case .available(let release):
                available = release
                releaseMessage = "Р”РѕСЃС‚СѓРїРЅР° РІРµСЂСЃРёСЏ \(release.version)"
            case .current: releaseMessage = "Р‘РѕР»РµРµ РЅРѕРІС‹С… СЂРµР»РёР·РѕРІ РЅРµС‚"
            case .limited: releaseMessage = "Р›РёРјРёС‚ GitHub. РџРѕРІС‚РѕСЂРёС‚СЊ РїРѕР·Р¶Рµ"
            case .unavailable: releaseMessage = "РќРµ СѓРґР°Р»РѕСЃСЊ РїСЂРѕРІРµСЂРёС‚СЊ. РџРѕРІС‚РѕСЂРёС‚СЊ"
            }
        }
    }

    private var automatic: Binding<Bool> {
        Binding(
            get: { status.phase != EACSpotifyOnly },
            set: { enabled in
                EACSetReplacementEnabled(enabled)
                status.phase = enabled ? EACWaiting : EACSpotifyOnly
                refresh()
            }
        )
    }

    private var usageNote: String {
        guard usageEnabled else { return "РЎС‡С‘С‚С‡РёРє РІС‹РєР»СЋС‡РµРЅ. Р’СЃРµ С„СѓРЅРєС†РёРё AntiCensor РґРѕСЃС‚СѓРїРЅС‹." }
        guard sourceStatus != nil else { return "Р—Р°РіСЂСѓР·РєР° РЅР°СЃС‚СЂРѕРµРє СЃС‡С‘С‚С‡РёРєР°вЂ¦" }
        guard usageHost != nil else { return "РЎРµСЂРІРµСЂ РЅРµ РїРѕРґРєР»СЋС‡С‘РЅ, СЃС‚Р°С‚РёСЃС‚РёРєР° РїРѕРєР° РЅРµ РѕС‚РїСЂР°РІР»СЏРµС‚СЃСЏ." }
        return "РџСЂРё РїСЂРѕРІРµСЂРєРµ РєР°С‚Р°Р»РѕРіР° РїРµСЂРµРґР°СЋС‚СЃСЏ РІРµСЂСЃРёСЏ РјРѕРґР° Рё С‡РёСЃР»Рѕ РґРЅРµР№ СЃ РїСЂРѕС€Р»РѕР№ РѕС‚РјРµС‚РєРё, РЅРµ С‡Р°С‰Рµ СЂР°Р·Р° РІ РґРµРЅСЊ."
    }

    private var usageFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("РўРѕР»СЊРєРѕ РґР»СЏ СЂР°Р·СЂР°Р±РѕС‚РєРё AntiCensor. РЎС‡С‘С‚С‡РёРє РїРѕРјРѕРіР°РµС‚ РїР»Р°РЅРёСЂРѕРІР°С‚СЊ РѕР±РЅРѕРІР»РµРЅРёСЏ Рё РѕС†РµРЅРёРІР°С‚СЊ РЅР°РіСЂСѓР·РєСѓ РЅР° РєР°С‚Р°Р»РѕРі.")
            Text(usageNote)
            DisclosureGroup("РљР°Рє СЂР°Р±РѕС‚Р°РµС‚ СЃС‡С‘С‚С‡РёРє") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("РќР°РіСЂСѓР·РєСѓ РѕС†РµРЅРёРІР°РµРј РїСЂРёРјРµСЂРЅРѕ, РїРѕ С‡РёСЃР»Сѓ Р°РєС‚РёРІРЅС‹С… СѓСЃС‚Р°РЅРѕРІРѕРє. РЎС‡С‘С‚С‡РёРє РЅРµ РёР·РјРµСЂСЏРµС‚ С‚СЂР°С„РёРє. РЎРІРµРґРµРЅРёСЏ Рѕ РІРµСЂСЃРёСЏС… РїРѕРјРѕРіР°СЋС‚ РїРѕРЅСЏС‚СЊ, РєР°РєРёРµ РёР· РЅРёС… РµС‰С‘ РЅСѓР¶РЅРѕ РїРѕРґРґРµСЂР¶РёРІР°С‚СЊ.")
                    if !usageEnabled || usageHost == nil {
                        Text("Р•СЃР»Рё СЃС‡С‘С‚С‡РёРє РІРєР»СЋС‡С‘РЅ Рё СЃРµСЂРІРµСЂ РїРѕРґРєР»СЋС‡С‘РЅ, РїСЂРё РїСЂРѕРІРµСЂРєРµ РєР°С‚Р°Р»РѕРіР° РїРµСЂРµРґР°СЋС‚СЃСЏ РІРµСЂСЃРёСЏ РјРѕРґР° Рё С‡РёСЃР»Рѕ РґРЅРµР№ СЃ РїСЂРѕС€Р»РѕР№ РѕС‚РјРµС‚РєРё, РЅРµ С‡Р°С‰Рµ СЂР°Р·Р° РІ РґРµРЅСЊ.")
                    }
                    Text("Р’ СЃС‚Р°С‚РёСЃС‚РёРєСѓ РЅРµ РІС…РѕРґСЏС‚ Р°РєРєР°СѓРЅС‚ Spotify, ID СѓСЃС‚СЂРѕР№СЃС‚РІР° Рё РёСЃС‚РѕСЂРёСЏ РїСЂРѕСЃР»СѓС€РёРІР°РЅРёСЏ. Cloudflare РІРёРґРёС‚ IP РїСЂРё РїРѕРґРєР»СЋС‡РµРЅРёРё. РЎС‡С‘С‚С‡РёРє СЃРѕС…СЂР°РЅСЏРµС‚ С‚РѕР»СЊРєРѕ РѕР±С‰РёРµ РёС‚РѕРіРё.")
                    if let host = usageHost {
                        Text(verbatim: host)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var catalogLabel: String {
        if status.catalogCount < 0 { return "РќРµРґРѕСЃС‚СѓРїРµРЅ" }
        if status.catalogCount == 0 { return "Р—Р°РіСЂСѓР·РєР°вЂ¦" }
        return "Р—Р°РїРёСЃРµР№ РІ Р±Р°Р·Рµ В· \(status.catalogCount)"
    }

    var body: some View {
        let item = display
        let sourceStatus = self.sourceStatus ?? "Р—Р°РіСЂСѓР·РєР° РёСЃС‚РѕС‡РЅРёРєРѕРІвЂ¦"
        List {
            Section(header: Text("Р’РѕСЃРїСЂРѕРёР·РІРµРґРµРЅРёРµ"), footer: Text(
                "РЎРµСЂР°СЏ E вЂ” РѕС‚РјРµС‚РєР° Spotify. РљСЂР°СЃРЅР°СЏ E РѕР·РЅР°С‡Р°РµС‚, С‡С‚Рѕ РЅР°Р№РґРµРЅР° Р·Р°РїРёСЃСЊ РІ РєР°С‚Р°Р»РѕРіРµ. Р—РµР»С‘РЅР°СЏ E РІ РјРёРЅРё-РїР»РµРµСЂРµ РїРѕСЏРІР»СЏРµС‚СЃСЏ РІРѕ РІСЂРµРјСЏ РїРѕРґРјРµРЅС‹."
            )) {
                SettingsToggle(title: "РђРІС‚РѕРїРѕРґРјРµРЅР°", subtitle: "РљСЂРѕРјРµ РёСЃРєР»СЋС‡РµРЅРёР№",
                               icon: "waveform", color: EeveeTheme.accent, isOn: automatic)
                    .disabled(status.phase == EACConflict)
                SettingsLink(title: "РСЃРєР»СЋС‡РµРЅРёСЏ", subtitle: "РўСЂРµРєРё Р±РµР· РїРѕРґРјРµРЅС‹",
                             icon: "minus.circle.fill", color: .red) {
                    EACExclusionsView()
                }
                .disabled(status.phase == EACConflict)
                SettingsLink(title: "РћС„Р»Р°Р№РЅ-Р·Р°РјРµРЅС‹", subtitle: "РЎРѕС…СЂР°РЅРµРЅРёРµ РЅР° СѓСЃС‚СЂРѕР№СЃС‚РІРµ",
                             icon: "arrow.down.circle.fill", color: .blue) {
                    EACOfflineView()
                }
                .disabled(status.phase == EACConflict)
                EACCacheMenu()
                    .disabled(status.phase == EACConflict)
            }

            Section(header: Text("РЎРѕСЃС‚РѕСЏРЅРёРµ")) {
                if status.phase == EACDownloading && signal >= 0 {
                    EACDownloadLabel(level: Int(signal), detail: detail)
                } else {
                    SettingsLabel(title: item.label, subtitle: detail, icon: item.icon, color: item.color)
                }
                SettingsLabel(title: "РџСЂРµРґР·Р°РіСЂСѓР·РєР°", subtitle: prefetch,
                              icon: "text.line.first.and.arrowtriangle.forward", color: .blue)
                EACCatalogMenu(subtitle: catalogLabel, sourceStatus: sourceStatus)
                Button(action: checkCatalog) {
                    SettingsLabel(title: "РћР±РЅРѕРІРёС‚СЊ РєР°С‚Р°Р»РѕРі",
                                  subtitle: checkingCatalog ? "Р—Р°РіСЂСѓР·РєР° РёСЃС‚РѕС‡РЅРёРєРѕРІвЂ¦" : (catalogMessage ?? sourceStatus),
                                  icon: "arrow.triangle.2.circlepath", color: .blue)
                }
                .disabled(checkingCatalog || status.phase == EACConflict)
            }

            Section(header: Text("РљРѕРЅС„РёРґРµРЅС†РёР°Р»СЊРЅРѕСЃС‚СЊ"), footer: usageFooter) {
                SettingsToggle(title: "РЎС‡С‘С‚С‡РёРє СѓСЃС‚Р°РЅРѕРІРѕРє", subtitle: "Р‘РµР· РґР°РЅРЅС‹С… Рѕ С‚СЂРµРєР°С…",
                               icon: "chart.bar.fill", color: .blue,
                               isOn: Binding(get: { usageEnabled }, set: { enabled in
                                   EACSetStatisticsEnabled(enabled)
                                   usageEnabled = enabled
                               }))
            }

            Section(header: Text("Рћ РїСЂРѕРµРєС‚Рµ")) {
                Button(action: checkRelease) {
                    SettingsLabel(title: "РџСЂРѕРІРµСЂРёС‚СЊ РѕР±РЅРѕРІР»РµРЅРёСЏ",
                                  subtitle: checkingRelease ? "РџСЂРѕРІРµСЂРєР° GitHubвЂ¦" : releaseMessage,
                                  icon: "arrow.down.circle.fill", color: EeveeTheme.accent)
                }
                .disabled(checkingRelease)
                if let release = available, let url = release.url {
                    Link(destination: url) {
                        SettingsLabel(title: "РћС‚РєСЂС‹С‚СЊ СЂРµР»РёР· \(release.version)",
                                      icon: "tag.fill", color: .orange, chevron: true)
                    }
                }
                if let telegram = URL(string: "https://t.me/EeveeAntiCensor") {
                    Link(destination: telegram) {
                        SettingsLabel(title: "Telegram", subtitle: "РЎР±РѕСЂРєРё Рё РЅРѕРІРѕСЃС‚Рё",
                                      icon: "paperplane.fill", color: .blue, chevron: true)
                    }
                    .accessibilityHint("РћС‚РєСЂС‹С‚СЊ РєР°РЅР°Р» EeveeAntiCensor")
                }
                if let chat = URL(string: "https://t.me/EeveeAntiCensorChat") {
                    Link(destination: chat) {
                        SettingsLabel(title: "РћС€РёР±РєРё Рё РїСЂРµРґР»РѕР¶РµРЅРёСЏ", subtitle: "Р§Р°С‚ РїСЂРѕРµРєС‚Р° РІ Telegram",
                                      icon: "bubble.left.and.bubble.right.fill", color: .purple, chevron: true)
                    }
                    .accessibilityHint("РћС‚РєСЂС‹С‚СЊ С‡Р°С‚ РІ Telegram, С‡С‚РѕР±С‹ СЃРѕРѕР±С‰РёС‚СЊ РѕР± РѕС€РёР±РєРµ РёР»Рё РїСЂРµРґР»РѕР¶РёС‚СЊ СѓР»СѓС‡С€РµРЅРёРµ")
                }
                if let repository = URL(string: EACRelease.repository) {
                    Link(destination: repository) {
                        SettingsLabel(title: "EeveeAntiCensor РЅР° GitHub", subtitle: "Р’РµСЂСЃРёСЏ \(Self.version)",
                                      icon: "arrow.up.right.square",
                                      color: EeveeTheme.accent, chevron: true)
                    }
                    .accessibilityHint("РћС‚РєСЂС‹С‚СЊ СЂРµРїРѕР·РёС‚РѕСЂРёР№ РїСЂРѕРµРєС‚Р°")
                }
            }
            EACPlayerClearance()
        }
        .eeveeSettingsStyle()
        .onAppear(perform: refresh)
        .onReceive(updates) { _ in refresh() }
    }
}

private struct EACExclusion: Identifiable {
    let id: String
    let title: String
    let artist: String

    init?(_ row: [String: String]) {
        guard let key = row["id"] else { return nil }
        id = key
        let name = row["title"] ?? ""
        title = name.isEmpty ? "РўСЂРµРє Spotify" : name
        artist = name.isEmpty ? key : (row["artist"] ?? "")
    }
}

private struct EACExclusionsView: View {
    @State private var tracks: [EACExclusion] = []
    @State private var loaded = false
    @State private var editing = false
    @State private var selected = Set<String>()
    @State private var confirming = false

    private func refresh() {
        EACReadExclusions { rows in
            tracks = rows.compactMap(EACExclusion.init).sorted {
                $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
            selected.formIntersection(tracks.map(\.id))
            if tracks.isEmpty { editing = false }
            loaded = true
        }
    }

    private func remove(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        EACRemoveExclusions(Array(ids))
        tracks.removeAll { ids.contains($0.id) }
        selected.removeAll()
        editing = false
    }

    private var controls: some View {
        HStack {
            if editing {
                Button(selected.count == tracks.count ? "РЎРЅСЏС‚СЊ РІС‹РґРµР»РµРЅРёРµ" : "Р’С‹РґРµР»РёС‚СЊ РІСЃРµ") {
                    if selected.count == tracks.count {
                        selected.removeAll()
                    } else {
                        selected = Set(tracks.map(\.id))
                    }
                }
            } else {
                Text("РўСЂРµРєРѕРІ В· \(tracks.count)").foregroundColor(.secondary)
            }
            Spacer()
            Button(editing ? "Р“РѕС‚РѕРІРѕ" : "РР·РјРµРЅРёС‚СЊ") {
                selected.removeAll()
                editing.toggle()
            }
        }
        .buttonStyle(BorderlessButtonStyle())
    }

    private func label(_ track: EACExclusion) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(track.title).foregroundColor(.primary).lineLimit(2)
            if !track.artist.isEmpty {
                Text(track.artist).font(.footnote).foregroundColor(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 3)
    }

    private func selectableRow(_ track: EACExclusion) -> some View {
        let checked = selected.contains(track.id)
        return Button {
            if checked { selected.remove(track.id) }
            else { selected.insert(track.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(checked ? EeveeTheme.accent : Color.secondary)
                    .accessibilityHidden(true)
                label(track)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .accessibilityValue(Text(checked ? "Р’С‹Р±СЂР°РЅРѕ" : "РќРµ РІС‹Р±СЂР°РЅРѕ"))
    }

    var body: some View {
        List {
            if !loaded {
                ProgressView()
            } else if tracks.isEmpty {
                SettingsLabel(title: "РќРµС‚ РёСЃРєР»СЋС‡РµРЅРёР№", subtitle: "Р”РѕР±Р°РІР»РµРЅРёРµ С‡РµСЂРµР· РјРµРЅСЋ РЅР° РѕР±Р»РѕР¶РєРµ",
                              icon: "music.note", color: EeveeTheme.accent)
            } else {
                Section {
                    controls
                    if editing {
                        Button("РЈРґР°Р»РёС‚СЊ РёР· РёСЃРєР»СЋС‡РµРЅРёР№ (\(selected.count))") { confirming = true }
                            .foregroundColor(selected.isEmpty ? Color.secondary : .red)
                            .disabled(selected.isEmpty)
                    }
                }
                Section(footer: Text("РЈРґР°Р»РµРЅРёРµ РёР· РёСЃРєР»СЋС‡РµРЅРёР№ СЃРЅРѕРІР° СЂР°Р·СЂРµС€Р°РµС‚ Р°РІС‚РѕРїРѕРґРјРµРЅСѓ. РўСЂРµРєРё РѕСЃС‚Р°РЅСѓС‚СЃСЏ РІ РјРµРґРёР°С‚РµРєРµ Spotify.")) {
                    if editing {
                        ForEach(tracks) { track in selectableRow(track) }
                    } else {
                        ForEach(tracks) { track in label(track) }
                            .onDelete { offsets in
                                remove(Set(offsets.map { tracks[$0].id }))
                            }
                    }
                }
            }
            EACPlayerClearance()
        }
        .eeveeSettingsStyle()
        .onAppear(perform: refresh)
        .alert(isPresented: $confirming) {
            Alert(title: Text("РЈР±СЂР°С‚СЊ РёР· РёСЃРєР»СЋС‡РµРЅРёР№?"),
                  message: Text("Р’С‹Р±СЂР°РЅРѕ С‚СЂРµРєРѕРІ вЂ” \(selected.count)."),
                  primaryButton: .destructive(Text("РЈРґР°Р»РёС‚СЊ")) { remove(selected) },
                  secondaryButton: .cancel(Text("РћС‚РјРµРЅР°")))
        }
    }
}

