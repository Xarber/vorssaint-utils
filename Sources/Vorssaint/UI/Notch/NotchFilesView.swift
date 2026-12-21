// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NotchFilesView: View {
    @ObservedObject var service: NotchService
    @ObservedObject private var shelf = ShelfService.shared
    @ObservedObject private var l10n = L10n.shared
    @State private var shareAnchor = ShelfSharePickerAnchor.Anchor()
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var archives = NotchFileToolsService.shared
    @ObservedObject private var media = NotchFileToolsService.shared.media
    @State private var actionInputs: [URL] = []
    @State private var supportedTools: [MediaTool] = []
    @State private var showingActions = false
    @State private var outputPanel: NSSavePanel?
#if VORSSAINT_DEVELOPMENT || VORSSAINT_FORK_INTEGRATIONS
    @ObservedObject private var nearby = LocalSendSession.shared
#endif
    @Environment(\.notchSettingsPreview) private var preview
    private var text: NotchFilesStrings { FeatureStrings.notchFiles(l10n.language) }

    private var presentedMediaSession: NotchMediaSession? {
        archives.mediaPresented && AppFeature.mediaTools.isAvailable ? archives.mediaSession : nil
    }

    private var showsTiles: Bool {
        !service.choosingFileDropDestination && !showsNearby && presentedMediaSession == nil && !shelf.items.isEmpty
    }

    /// An archive's outcome, below whatever the shelf shows.
    private var showsArchiveStatus: Bool {
        !service.choosingFileDropDestination && !showsNearby && !archives.mediaPresented && AppFeature.mediaTools.isAvailable
    }

    var body: some View {
        VStack(spacing: NotchLayout.rowSpacing) {
            if service.choosingFileDropDestination {
                GeometryReader { geometry in
                    let destinations = service.fileDropDestinations
                    let frames = NotchFileToolsSupport.dropFrames(
                        destinations: destinations, in: CGRect(origin: .zero, size: geometry.size))
                    ForEach(destinations, id: \.self) { destination in
                        if let frame = frames[destination] {
                            let compact = destinations.contains(.nearby) && (destination == .airDrop || destination == .nearby)
                            dropDestination(destination, compact: compact)
                                .frame(width: frame.width, height: frame.height)
                                .position(x: frame.midX, y: frame.midY)
                        }
                    }
                }
            } else if showsNearby {
                nearbyPanel
            } else if let session = presentedMediaSession {
                MediaWorkspaceView(compact: true, onClose: archives.closeMedia,
                                   media: media, initialInputs: session.inputs,
                                   initialTool: session.tool, preservesServiceState: true,
                                   acceptsDirectDrops: false, workspace: archives.mediaSelection,
                                   onContentHeightChange: { mediaHeightChanged($0, id: session.id) },
                                   onToolChange: { service.refreshPresentation(transitionContent: .replace) })
                    .id(session.id)
            } else if shelf.items.isEmpty {
                NotchEmptyView(symbol: "tray.and.arrow.down", message: FeatureStrings.notch(l10n.language).dropHint)
                    .frame(maxHeight: .infinity)
                    .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), style: StrokeStyle(lineWidth: 0.75, dash: [4, 5])) }
            } else {
                ShelfTilesView(items: shelf.visibleItems,
                               contentRevision: shelf.contentRevision,
                               selection: shelf.selection,
                               expandedBatches: shelf.expandedBatches,
                               pinnedIDs: shelf.pinnedIDs,
                               revealID: shelf.revealTargetID,
                               revealSerial: shelf.addSerial,
                               sideways: true)
                    .frame(maxHeight: .infinity)
            }
            if showsArchiveStatus {
                archiveStatus
                if archives.mediaSession != nil {
                    Button(action: archives.showMedia) {
                        Label(text.resumeMedia, systemImage: "wand.and.stars")
                    }.controlSize(.small)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The shelf's hint and its actions sit in the island's top row, so the
        // tiles take the whole page; a running archive shows its progress there.
        .notchBand(leading: {
            if showsArchiveStatus, archives.isRunning {
                archiveProgress
            } else if showsTiles {
                shelfHint
            }
        }, trailing: {
            if showsTiles { shelfActions }
        })
        .onChange(of: archives.mediaSession?.id) {
            service.refreshPresentation()
        }
        .onChange(of: archives.mediaPresented) { service.refreshPresentation() }
        .onChange(of: showingActions || outputPanel != nil) { _, active in service.keepFileInteractionOpen(active) }
        .onDisappear {
            outputPanel?.cancel(nil)
            outputPanel = nil
            // Only the island's own page holds the island open.
            if !preview { service.keepFileInteractionOpen(false) }
        }
        .onChange(of: features.revision) {
            if !AppFeature.mediaTools.isAvailable {
                archives.syncWithPreferences()
                showingActions = false
                outputPanel?.cancel(nil)
            }
        }
    }

    private func mediaHeightChanged(_ height: CGFloat, id: UUID) {
        let previous = archives.mediaContentHeight
        archives.updateMediaHeight(id: id, height: height)
        // Start the native resize in the same layout callback. Waiting for a
        // second SwiftUI update leaves the new controls inside the old frame,
        // and an unrelated preference refresh can settle it without animation.
        if archives.mediaContentHeight != previous { service.refreshPresentation() }
    }

    private var showsNearby: Bool {
#if VORSSAINT_DEVELOPMENT || VORSSAINT_FORK_INTEGRATIONS
        !preview && (nearby.offer != nil || !nearby.files.isEmpty)
#else
        false
#endif
    }

    @ViewBuilder private var nearbyPanel: some View {
#if VORSSAINT_DEVELOPMENT || VORSSAINT_FORK_INTEGRATIONS
        ScrollView {
            NearbyTransferControls(session: nearby, compact: true)
            if NearbyFeatureLifecycle.hasQuickShare, !nearby.files.isEmpty, !nearby.sending {
                Button {
                    shareAnchor.present(nearby.files)
                } label: {
                    Label("Quick Share via NearDrop", systemImage: "arrow.left.arrow.right.circle")
                }
                .background(ShelfSharePickerAnchor(anchor: shareAnchor))
                if !AppFeature.localSend.isAvailable || !LocalSendSession.available {
                    Button("Clear", action: nearby.clearStagedFiles)
                }
            }
        }
        .onAppear { service.keepFileInteractionOpen(true) }
        .onDisappear { service.keepFileInteractionOpen(false) }
#endif
    }

    private func dropDestination(_ destination: NotchFileDropDestination, compact: Bool) -> some View {
        let title: String
        let symbol: String
        switch destination {
        case .shelf:
            title = FeatureStrings.notch(l10n.language).files
            symbol = "tray.and.arrow.down"
        case .airDrop:
            title = "AirDrop"
            symbol = "dot.radiowaves.left.and.right"
        case .nearby:
            title = "Nearby Devices"
            symbol = "point.3.connected.trianglepath.dotted"
        case .optimizeMedia:
            title = text.optimizeMedia
            symbol = "wand.and.stars"
        }
        let selected = service.targetedFileDrop == destination
        let available = destination != .optimizeMedia || archives.canAcceptMediaDrop
        let layout = compact ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 12))
        return layout {
            Image(systemName: symbol).font(.system(size: compact ? 14 : 28, weight: .light))
            Text(title).font(.callout.weight(.medium)).multilineTextAlignment(.center)
                .lineLimit(compact ? 1 : 2).minimumScaleFactor(0.8)
            if !available { Text(l10n.s.mediaRunning).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(compact ? 4 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(selected ? 0.14 : 0.04), in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.white.opacity(selected ? 0.7 : 0.2), lineWidth: selected ? 1.5 : 0.75)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .opacity(available ? 1 : 0.5)
    }

    // A sheet dims the window's transparent margins. A native menu keeps the
    // explicit confirmation beside its trigger and uses the existing menu tracking.
    private var clearMenu: some View {
        Menu {
            Button(l10n.s.shelfClearAll, role: .destructive) { shelf.clear() }
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
        } label: {
            Image(systemName: "trash")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 28, height: 28)
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(archives.isRunning)
        .help(l10n.s.shelfClearAll)
        .accessibilityLabel(l10n.s.shelfClearAll)
    }

    private var fileActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { showingActions = false; chooseArchiveDestination() } label: {
                Label(text.archive, systemImage: "doc.zipper")
            }
            Text(text.archiveHint).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !supportedTools.isEmpty {
                Divider()
                ForEach(supportedTools) { tool in
                    Button {
                        showingActions = false
                        archives.openMedia(tool, inputs: actionInputs)
                    } label: { Text(toolTitle(tool)) }
                }
            }
        }
        .buttonStyle(.borderless)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Two lines of quiet guidance, or how many tiles are selected.
    @ViewBuilder private var shelfHint: some View {
        if shelf.selection.isEmpty {
            Text(l10n.s.shelfHint)
                .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                .help(l10n.s.shelfHint)
        } else {
            Text(String(format: l10n.s.shelfSelectedFormat, shelf.selection.count))
                .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var shelfActions: some View {
        HStack(spacing: 6) {
            if AppFeature.mediaTools.isAvailable {
                NotchIconButton(symbol: "wand.and.stars", title: l10n.s.mediaName) {
                    // Resolution touches the disk; ask the shelf for it off
                    // the main thread and ignore a second click meanwhile.
                    guard let origin = shareAnchor.origin else { return }
                    shelf.resolveActionFiles(.mediaTools, from: origin) { urls in
                        guard AppFeature.mediaTools.isAvailable, archives.canAcceptMediaDrop else { return }
                        actionInputs = urls
                        supportedTools = MediaTool.allCases.filter { $0.acceptsInputs(urls) }
                        showingActions = !urls.isEmpty
                    }
                }
                .disabled(!shelf.hasFilesForActions || !archives.canAcceptMediaDrop)
                .popover(isPresented: $showingActions) { fileActions.padding(14).frame(width: 270) }
            }
            NotchIconButton(symbol: "dot.radiowaves.left.and.right", title: "AirDrop") {
                guard let origin = shareAnchor.origin else { return }
                shelf.resolveActionFiles(.shareSheet, from: origin) { urls in
                    guard !urls.isEmpty else { return }
                    service.airDropShelfFiles(urls)
                }
            }
            .disabled(!shelf.hasFilesForActions)
            NotchIconButton(symbol: "square.and.arrow.up", title: l10n.s.shelfActionShare) {
                guard let origin = shareAnchor.origin else { return }
                shelf.resolveActionFiles(.shareSheet, from: origin) { urls in
                    guard !urls.isEmpty else { return }
                    shareAnchor.present(urls)
                }
            }
            .background(ShelfSharePickerAnchor(anchor: shareAnchor))
            .disabled(!shelf.hasFilesForActions)
            // The shelf's trash takes the selection first, the whole
            // shelf only when nothing is selected.
            if shelf.selection.isEmpty {
                clearMenu
            } else {
                NotchIconButton(symbol: "trash.fill", title: l10n.s.shelfRemoveSelected) {
                    shelf.removeItems(Array(shelf.selection))
                }
                .disabled(archives.isRunning)
            }
        }
    }

    /// The count alone where the whole status would be cut beside the camera.
    private var archiveProgress: some View {
        let count = "\(archives.completed)/\(archives.total)"
        return HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            ViewThatFits(in: .horizontal) {
                Text("\(text.archive) · \(count)")
                Text(count)
            }
            .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            NotchIconButton(symbol: "xmark", title: l10n.s.uninstallerCancel, action: archives.cancel)
                .disabled(archives.wasCancelled)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(text.archive) · \(count)")
    }

    /// How the last archive ended; its progress shows in the island's top row.
    @ViewBuilder private var archiveStatus: some View {
        if archives.isRunning {
            EmptyView()
        } else if let failure = archives.failure {
            Text(failure).font(.caption).foregroundStyle(.orange).lineLimit(3)
        } else if !archives.outputURLs.isEmpty {
            HStack {
                Label(text.saved, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Spacer()
                Button(l10n.s.mediaOpenInFinder) {
                    NSWorkspace.shared.activateFileViewerSelecting(archives.outputURLs)
                }
            }.font(.caption).controlSize(.small)
        } else if archives.wasCancelled {
            Text(l10n.s.mediaCancelled).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func toolTitle(_ tool: MediaTool) -> String {
        switch tool {
        case .videoCompressor: return l10n.s.mediaToolVideo
        case .gifMaker: return l10n.s.mediaToolGIF
        case .imageCompressor: return l10n.s.mediaToolImage
        case .textExtractor: return l10n.s.mediaToolText
        }
    }

    private func chooseArchiveDestination() {
        guard outputPanel == nil, !actionInputs.isEmpty, AppFeature.mediaTools.isAvailable else { return }
        let inputs = actionInputs
        let multiple = inputs.count > 1
        let panel: NSSavePanel
        if multiple {
            let folder = NSOpenPanel()
            folder.canChooseFiles = false
            folder.canChooseDirectories = true
            folder.allowsMultipleSelection = false
            panel = folder
        } else {
            panel = NSSavePanel()
            panel.allowedContentTypes = [.zip]
            panel.nameFieldStringValue = MediaSupport.uniqueOutputURL(
                in: inputs[0].deletingLastPathComponent(), baseName: inputs[0].lastPathComponent,
                fileExtension: "zip").lastPathComponent
        }
        panel.directoryURL = inputs[0].deletingLastPathComponent()
        panel.message = text.archiveHint
        outputPanel = panel
        let completed: (NSApplication.ModalResponse) -> Void = { response in
            outputPanel = nil
            guard response == .OK, let destination = panel.url,
                  AppFeature.mediaTools.isAvailable, AppFeature.shelf.isAvailable,
                  NotchSupport.isEnabled() else { return }
            archives.archive(inputs, destination: destination, directory: multiple)
            service.open(.files)
        }
        guard let island = service.presentationWindow, island.isVisible else {
            NSApp.activate(ignoringOtherApps: true)
            panel.begin(completionHandler: completed)
            return
        }
        // The island floats above ordinary windows, and a sheet would move and
        // reskin it. The panel opens on its own just above it instead, and the
        // pending outputPanel keeps the island open meanwhile.
        panel.level = NSWindow.Level(rawValue: island.level.rawValue + 1)
        // Like the island's other dialogs, it stays up while another app is active.
        panel.hidesOnDeactivate = false
        panel.begin { response in
            completed(response)
            // Dismissal restores the previous key window after this callback.
            DispatchQueue.main.async { if service.expanded { island.makeKey() } }
        }
        NSApp.activate(ignoringOtherApps: true)
        // Activation alone can leave the nonactivating island holding focus.
        panel.makeKeyAndOrderFront(nil)
    }

}
