import SwiftUI
import AppKit
import DaphtZingsCore

// MARK: - Display names

extension AspectMode {
    var displayName: String {
        switch self {
        case .original: return "Original"
        case .force43: return "Force 4:3"
        case .preserve: return "Preserve"
        case .ignore: return "Ignore (stretch)"
        }
    }
}

extension Renderer {
    var displayName: String {
        switch self {
        case .automatic: return "Automatic (Metal-backed)"
        case .opengl: return "OpenGL"
        case .vulkan: return "Vulkan"
        }
    }
}

// MARK: - Reusable field groups (global settings and per-game overrides)

struct OptionalIntRow: View {
    let title: String
    @Binding var value: Int?
    let range: ClosedRange<Int>
    let defaultValue: Int
    var unit = ""

    var body: some View {
        HStack {
            Toggle(title, isOn: Binding(
                get: { value != nil },
                set: { value = $0 ? defaultValue : nil }
            ))
            if let current = value {
                Spacer()
                Text("\(current)\(unit)").monospacedDigit().foregroundStyle(Theme.textSecondary)
                Stepper("\(title) value", value: Binding(get: { current }, set: { value = $0 }), in: range)
                    .labelsHidden()
            }
        }
    }
}

struct OptionalDoubleRow: View {
    let title: String
    @Binding var value: Double?
    let defaultValue: Double

    var body: some View {
        HStack {
            Toggle(title, isOn: Binding(
                get: { value != nil },
                set: { value = $0 ? defaultValue : nil }
            ))
            if let current = value {
                Spacer()
                TextField("Value", value: Binding(get: { current }, set: { value = $0 }), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel(title)
            }
        }
    }
}

private struct VolumeRow: View {
    let title: String
    @Binding var value: Int

    var body: some View {
        HStack {
            Text(title)
            Slider(value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }), in: 0...64, step: 1)
                .accessibilityLabel(title)
            Text("\(value)").monospacedDigit().frame(width: 28, alignment: .trailing)
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct ExtraArgsField: View {
    @Binding var arguments: [String]
    @State private var text = ""

    var body: some View {
        TextField("Extra arguments", text: $text, prompt: Text("-opengl -fullscreen_window"))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12, design: .monospaced))
            .onAppear { text = arguments.joined(separator: " ") }
            .onChange(of: text) { _, newValue in
                arguments = newValue.split(whereSeparator: { $0 == " " }).map(String.init)
            }
            .accessibilityLabel("Extra Hypseus arguments")
    }
}

struct VideoFields: View {
    @Binding var s: HypseusSettings

    var body: some View {
        Group {
        Toggle("Fullscreen", isOn: $s.fullscreen)
        OptionalIntRow(title: "Window width", value: $s.windowWidth, range: 320...7680, defaultValue: 1280, unit: " px")
        OptionalIntRow(title: "Window height", value: $s.windowHeight, range: 240...4320, defaultValue: 960, unit: " px")
        Stepper(value: $s.scaleFactor, in: 10...300, step: 5) { Text("Scale factor: \(s.scaleFactor)%") }
        Stepper(value: $s.shiftX, in: -200...200) { Text("Shift X: \(s.shiftX)") }
        Stepper(value: $s.shiftY, in: -200...200) { Text("Shift Y: \(s.shiftY)") }
        Picker("Rotate", selection: $s.rotate) {
            ForEach([0, 90, 180, 270], id: \.self) { Text("\($0)°").tag($0) }
        }
        Toggle("Linear scaling", isOn: $s.linearScale)
        Toggle("Scanlines", isOn: $s.scanlines)
        Toggle("Deinterlace blend", isOn: $s.blend)
        }
        Group {
        OptionalIntRow(title: "Luma", value: $s.luma, range: 0...255, defaultValue: 128)
        Picker("Aspect", selection: $s.aspect) {
            ForEach(AspectMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        Picker("Renderer", selection: $s.renderer) {
            ForEach(Renderer.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        Toggle("VSync", isOn: $s.vsync)
        Toggle("Show bezel", isOn: $s.useBezel)
        Toggle("Score panel", isOn: $s.scorePanel)
        Toggle("Score bezel", isOn: $s.scoreBezel)
        }
    }
}

struct AudioFields: View {
    @Binding var s: HypseusSettings

    var body: some View {
        VolumeRow(title: "Disc volume", value: $s.volumeVLDP)
        VolumeRow(title: "Game volume", value: $s.volumeNonVLDP)
        Toggle("Start silent", isOn: $s.startSilent)
    }
}

struct InputFields: View {
    @Binding var s: HypseusSettings

    var body: some View {
        Toggle("Use gamepad", isOn: $s.gamepad)
        Toggle("ManyMouse (multiple mice / light guns)", isOn: $s.manyMouse)
        OptionalIntRow(title: "Sinden border", value: $s.sindenBorder, range: 1...30, defaultValue: 4, unit: " px")
        Toggle("Hide crosshair", isOn: $s.noCrosshair)
    }
}

struct AdvancedFields: View {
    @Binding var s: HypseusSettings

    var body: some View {
        OptionalDoubleRow(title: "Seek frames per ms", value: $s.seekFramesPerMs, defaultValue: 20)
        OptionalIntRow(title: "Minimum seek delay", value: $s.minSeekDelay, range: 0...2000, defaultValue: 0, unit: " ms")
        Toggle("Blank searches", isOn: $s.blankSearches)
        Toggle("Fast boot", isOn: $s.fastboot)
        Toggle("Cheat", isOn: $s.cheat)
        ExtraArgsField(arguments: $s.extraArguments)
    }
}

// MARK: - Settings window

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    private var global: Binding<HypseusSettings> {
        Binding(get: { model.globalSettings }, set: { model.setGlobalSettings($0) })
    }

    var body: some View {
        TabView {
            LibrarySettingsTab()
                .tabItem { Label("Library", systemImage: "externaldrive") }
            Form { VideoFields(s: global) }
                .formStyle(.grouped)
                .tabItem { Label("Video", systemImage: "display") }
            AudioSettingsTab(settings: global)
                .tabItem { Label("Audio", systemImage: "speaker.wave.2") }
            Form { InputFields(s: global) }
                .formStyle(.grouped)
                .tabItem { Label("Input", systemImage: "gamecontroller") }
            Form { AdvancedFields(s: global) }
                .formStyle(.grouped)
                .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
            FanGamesSettingsTab()
                .tabItem { Label("Fan Games", systemImage: "arrow.triangle.2.circlepath") }
            ArtworkSettingsTab()
                .tabItem { Label("Artwork", systemImage: "photo.on.rectangle.angled") }
        }
        .frame(width: 600, height: 520)
    }
}

private struct AudioSettingsTab: View {
    @Binding var settings: HypseusSettings
    @AppStorage("uiSounds") private var uiSounds = true

    var body: some View {
        Form {
            Section("Hypseus") { AudioFields(s: $settings) }
            Section("DaphtZings") {
                Toggle("UI sounds (flip tick in the carousel)", isOn: $uiSounds)
            }
        }
        .formStyle(.grouped)
    }
}

private struct LibrarySettingsTab: View {
    @EnvironmentObject private var model: AppModel
    @State private var showBuildHelp = false

    var body: some View {
        Form {
            Section("Library folder") {
                LabeledContent("Root") {
                    Text(model.paths.root.path)
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                HStack {
                    Button("Choose…") { model.chooseLibraryRoot() }
                    Button("Reset to Default") { model.resetLibraryRoot() }
                    Button("Show in Finder") { NSWorkspace.shared.open(model.paths.root) }
                    Spacer()
                    Button {
                        model.rescan()
                    } label: {
                        if model.isScanning {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Rescan", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(model.isScanning)
                }
                Picker("When importing files", selection: $model.importMode) {
                    ForEach(ImportModeChoice.allCases) { Text($0.title).tag($0) }
                }
            }

            Section("External libraries (EmuELEC · Batocera · RetroPie)") {
                if model.paths.externalRoots.isEmpty {
                    Text("None added. Add the roms folder of an EmuELEC, Batocera or RetroPie install to scan its daphne and singe folders.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(model.paths.externalRoots, id: \.self) { url in
                    HStack {
                        Image(systemName: "folder")
                        Text(url.path)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button {
                            model.removeExternalRoot(url)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(url.lastPathComponent)")
                    }
                }
                Button { model.addExternalRoot() } label: { Label("Add Library…", systemImage: "plus") }
            }

            Section("Hypseus") {
                LabeledContent("Status") {
                    if let url = model.hypseusURL {
                        Label("Found", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            .help(url.path)
                    } else {
                        Label("Not found", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
                if let url = model.hypseusURL {
                    LabeledContent("Location") {
                        Text(url.path)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
                HStack {
                    Button("Choose Binary…") { model.chooseHypseusBinary() }
                    if model.customHypseusPath != nil {
                        Button("Use Automatic") { model.clearCustomHypseus() }
                    }
                    Button("Check Again") { model.refreshHypseus() }
                    Spacer()
                    Button("How to build…") { showBuildHelp = true }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showBuildHelp) {
            HypseusMissingView().environmentObject(model)
        }
    }
}

private struct FanGamesSettingsTab: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("autoSyncOnLaunch") private var autoSync = false

    var body: some View {
        Form {
            Section("hypseus_singe_data") {
                LabeledContent("Last synced release") {
                    Text(model.lastSyncTag ?? "Never")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(model.lastSyncTag == nil ? .secondary : .primary)
                }
                HStack {
                    Button {
                        Task { await model.syncScripts() }
                    } label: {
                        if model.isSyncing {
                            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Syncing…") }
                        } else {
                            Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(model.isSyncing)
                    if let message = model.syncMessage {
                        Text(message).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Toggle("Check for new fan games when DaphtZings launches", isOn: $autoSync)
            }
            Section {
                Text("Sync downloads the official open-source script repository. It contains Singe scripts, frame files and zip ROMs only. Video and audio for each game come from your own discs.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}


private struct ArtworkSettingsTab: View {
    @EnvironmentObject private var model: AppModel

    private func binding<T>(_ key: WritableKeyPath<ArtworkScraperOptions, T>) -> Binding<T> {
        Binding(get: { model.artworkOptions[keyPath: key] },
                set: { var o = model.artworkOptions; o[keyPath: key] = $0; model.artworkOptions = o })
    }
    private func optionalText(_ key: WritableKeyPath<ArtworkScraperOptions, String?>) -> Binding<String> {
        Binding(get: { model.artworkOptions[keyPath: key] ?? "" },
                set: { var o = model.artworkOptions; o[keyPath: key] = $0.isEmpty ? nil : $0; model.artworkOptions = o })
    }

    var body: some View {
        Form {
            Section {
                Text("Downloads marquees, cabinet photos, flyers, title screens and gameplay shots for your library into ~/DaphtZings/artwork/<game>/. They show up in the 3D arcade, Flip and List views. For personal use.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Sources") {
                Toggle("LaunchBox Games Database (no account needed)", isOn: binding(\.useLaunchBox))
                Toggle("Arcade Database (games that also run in MAME)", isOn: binding(\.useArcadeDatabase))
                Toggle("ScreenScraper (your account)", isOn: binding(\.useScreenScraper))
                if model.artworkOptions.useScreenScraper {
                    TextField("ScreenScraper user", text: optionalText(\.screenScraperUser))
                    SecureField("ScreenScraper password", text: optionalText(\.screenScraperPassword))
                    TextField("Developer ID", text: optionalText(\.screenScraperDevID))
                    SecureField("Developer password", text: optionalText(\.screenScraperDevPassword))
                    Toggle("Also download preview videos", isOn: binding(\.includeVideo))
                }
                Toggle("Replace artwork that's already there", isOn: binding(\.overwriteExisting))
            }
            Section {
                HStack {
                    Button(model.isScrapingArt ? "Downloading…" : "Download Artwork Now") {
                        Task { await model.downloadArtwork() }
                    }
                    .disabled(model.isScrapingArt)
                    if let p = model.artProgress {
                        ProgressView(value: Double(p.completed), total: Double(max(p.total, 1)))
                            .frame(maxWidth: 180)
                        Text(p.currentTitle).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    }
                }
                if let msg = model.artMessage { Text(msg).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
    }
}
