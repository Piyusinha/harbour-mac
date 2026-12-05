import SwiftUI
import AppKit
import HarborCore
import HarborSDK
import HarborDesign
import HarborExtensionHost

/// The dock: a Liquid Glass slab with app icons, folders, stacks, Trash and
/// widgets, laid out along a screen edge inside a transparent panel.
///
/// Layout is computed by `DockSceneLayout` (pure, tested) and every element is
/// placed absolutely in panel coordinates, which keeps magnification smooth and
/// lets pop-ups float above the slab. The hosting panel only accepts clicks in
/// the regions this view reports through `DockHostBridge`.
public struct DockRootView: View {
    @ObservedObject private var store: DockStore
    @ObservedObject private var registry: ExtensionRegistry
    @ObservedObject private var bridge: DockHostBridge
    private let displayID: String?
    /// The physical display (`DisplayInfo.id`) the dock is on; picks the wallpaper tint.
    private let screenID: String?

    @StateObject private var model = DockInteractionModel()
    @State private var measuredSize: CGSize = .zero
    @State private var floatingRegions: [CGRect] = []
    @FocusState private var focusedItem: UUID?
    /// A folder/stack pop-up opened with the mouse made the panel key so its
    /// arrow keys and Escape work; the keyboard goes back when it closes
    /// (`returnKeyOnPopupClose`), unless it closed by opening something or by
    /// a click elsewhere (those already move the keyboard).
    @State private var popupHoldsKey = false
    @State private var returnKeyOnPopupClose = false
    /// Edit mode made the panel key, so ⌘Z/⇧⌘Z, Return (Done) and Escape work
    /// without ⌃F3; leaving edit mode gives the keyboard back.
    @State private var editingHoldsKey = false
    @ObservedObject private var systemAccessibility = SystemAccessibilitySettings.shared
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameters:
    ///   - displayID: picks the Dock Space (nil = active Space).
    ///   - screenID: the physical display the dock is drawn on (wallpaper tint); defaults to `displayID`.
    public init(store: DockStore, registry: ExtensionRegistry, displayID: String?, screenID: String? = nil, bridge: DockHostBridge) {
        self.store = store
        self.registry = registry
        self.displayID = displayID
        self.screenID = screenID
        self.bridge = bridge
    }

    // MARK: Derived

    /// Light/Dark already resolved against the system when "Follow system appearance" is on.
    /// Wallpaper tint applied for the physical screen this dock is on (Tinted + "Match wallpaper").
    private var appearance: DockAppearance { store.effectiveAppearance(forDisplay: displayID, screen: screenID ?? displayID) }
    private var behaviour: DockBehaviour { store.behaviour }
    private var position: DockPosition { behaviour.position }
    /// Harbor's switches, `NSWorkspace` and SwiftUI's environment combined
    /// (any one on turns the option on); passed down as `\.harborAccessibility`.
    private var accessibilityOptions: HarborAccessibilityOptions {
        HarborAccessibilityOptions.resolve(
            harborReduceMotion: behaviour.reduceMotion, harborReduceTransparency: appearance.reduceTransparency,
            harborIncreaseContrast: appearance.increaseContrast,
            systemReduceMotion: systemReduceMotion || systemAccessibility.reduceMotion,
            systemReduceTransparency: systemReduceTransparency || systemAccessibility.reduceTransparency,
            systemIncreaseContrast: systemContrast == .increased || systemAccessibility.increaseContrast,
            dynamicTypeSize: dynamicTypeSize)
    }
    private var reduceMotion: Bool { accessibilityOptions.reduceMotion }
    private var increaseContrast: Bool { accessibilityOptions.increaseContrast }
    private var palette: MaterialPalette {
        let p = MaterialPalette.forMaterial(appearance.material, tint: appearance.tint, opacity: appearance.glassOpacity)
        return increaseContrast ? p.withIncreasedContrast() : p
    }

    private var panelSize: CGSize { bridge.panelSize == .zero ? measuredSize : bridge.panelSize }

    /// Icon size after shrinking to fit the display.
    private func fittedMetrics(rows: [[DockEntry]], rowMode: RowMode) -> DockGeometry.Metrics {
        let requested = appearance.iconSize.clamped(to: DockAppearance.iconSizeRange)
        let base = DockGeometry.Metrics(appearance: appearance, iconSize: requested, rowMode: rowMode)
        let available = Double(position.isVertical ? panelSize.height : panelSize.width) - 24
        guard available > 0 else { return base }
        let length = rows.map { row in mainLengths(row, metrics: base).reduce(0, +) + base.itemGap * Double(max(0, row.count - 1)) }.max() ?? 0
        let fitted = DockGeometry.fittedIconSize(requested: requested, contentLength: length + 2 * base.padding, available: available)
        return base.withIconSize(fitted)
    }

    /// Rows with as many running apps as fit at the requested icon size; the
    /// rest go into the overflow stack. Pinned apps never move: if they alone
    /// don't fit, `fittedMetrics` shrinks the icons as before.
    private func fittingRows(rowMode: RowMode) -> [[DockEntry]] {
        let rows = store.rows(forDisplay: displayID)
        let requested = appearance.iconSize.clamped(to: DockAppearance.iconSizeRange)
        let base = DockGeometry.Metrics(appearance: appearance, iconSize: requested, rowMode: rowMode)
        // Leave room for magnification at both ends and a margin to the screen edges.
        let available = Double(position.isVertical ? panelSize.height : panelSize.width)
            - 24 - 2 * base.padding - 2 * requested * appearance.magnification.amplitude - 48
        guard available > 0 else { return rows }
        func length(_ rows: [[DockEntry]]) -> Double {
            rows.map { row in mainLengths(row, metrics: base).reduce(0, +) + base.itemGap * Double(max(0, row.count - 1)) }.max() ?? 0
        }
        let current = length(rows)
        guard current > available else { return rows }
        let all = rows.joined()
        // Only the extra running apps give way; Finder, essentials and suggestions stay.
        let runningIDs = Set(store.runningApps.map(DockLayoutEngine.transientID(for:)))
        let shownRunning = all.filter { runningIDs.contains($0.id) }.count
        let hasOverflow = all.contains { $0.item.content.isAppOverflow }
        let slot = requested + base.itemGap
        let excess = Int(((current - available) / slot).rounded(.up)) + (hasOverflow ? 0 : 1)
        return store.rows(forDisplay: displayID, runningLimit: max(0, shownRunning - excess))
    }

    /// Two-row docks with "widget row on hover": only the app row until the
    /// pointer is over the dock (or something there is open: a menu, pop-up,
    /// edit mode, keyboard focus, a drag); then the widgets above the apps. The
    /// app row stays nearest the screen edge, so icons don't move under the pointer.
    private func visibleRows(_ rows: [[DockEntry]], rowMode: RowMode) -> [[DockEntry]] {
        guard rowMode == .two, behaviour.widgetRowOnHover, !position.isVertical else { return rows }
        let apps = rows.filter { row in !row.allSatisfy { $0.shelf == .widgets } }
        let widgets = rows.filter { row in !row.isEmpty && row.allSatisfy { $0.shelf == .widgets } }
        guard !widgets.isEmpty else { return rows }
        let reveal = model.pointer != nil || store.isEditing || model.popup != nil || model.keyboardActive
            || model.dragging != nil || model.contextMenuOpen || model.showingGallery || model.isDropTargetingDock
        return reveal ? widgets + apps : apps
    }

    /// Resting lengths (compact widgets closed): what fitting to the screen uses,
    /// so opening a widget never pushes apps into the stack.
    private func mainLengths(_ row: [DockEntry], metrics: DockGeometry.Metrics) -> [Double] {
        row.map { mainExtent(displayedContent($0, resting: true), metrics: metrics) }
    }

    private var compactsWidgets: Bool { behaviour.compactWidgets && !position.isVertical && !store.isEditing }

    /// The widget size drawn now: Small (icon-sized) for a Medium/Large widget
    /// at rest, its own size while open.
    private func displayedWidgetSize(_ entry: DockEntry, _ w: WidgetInstance, resting: Bool = false) -> WidgetSize {
        guard compactsWidgets, w.size > .small else { return w.size }
        return !resting && model.expandedWidget == entry.id ? w.size : .small
    }

    private func displayedContent(_ entry: DockEntry, resting: Bool = false) -> DockItemContent {
        guard case .widget(var w) = entry.item.content else { return entry.item.content }
        w.size = displayedWidgetSize(entry, w, resting: resting)
        return .widget(w)
    }

    private func mainExtent(_ content: DockItemContent, metrics: DockGeometry.Metrics) -> Double {
        if position.isVertical, case .widget = content { return metrics.widgetUnit }
        return metrics.extent(of: content)
    }

    private func crossExtent(_ content: DockItemContent, metrics: DockGeometry.Metrics) -> Double {
        switch content {
        case .widget(let w): return position.isVertical ? metrics.widgetMetrics(w.size).width : metrics.widgetUnit
        case .divider: return metrics.dividerLength
        case .spacer: return metrics.iconSize
        default: return metrics.iconSize
        }
    }

    private func sceneLayout(rows: [[DockEntry]], metrics: DockGeometry.Metrics) -> DockSceneLayout {
        let items = rows.map { row in
            row.map { e in
                DockSceneLayout.Item(mainExtent: mainExtent(displayedContent(e), metrics: metrics),
                                     crossExtent: crossExtent(displayedContent(e), metrics: metrics),
                                     magnifiable: e.item.content.isMagnifiable)
            }
        }
        let depth = metrics.bodyDepth(rows.map { $0.map(\.item.content) })
        let hidden = bridge.isRevealed ? 0 : DockGeometry.hiddenOffset(dockDepth: depth, edgeOffset: behaviour.edgeOffset)
        // Reduce Motion: no magnification (canvas, Accessibility board).
        let magnifying = !store.isEditing && model.dragging == nil && model.popup == nil && !reduceMotion
        let pointer = model.pointer.map { (x: Double($0.x), y: Double($0.y)) }
        return DockSceneLayout(.init(rows: items, position: position,
                                     panelWidth: Double(panelSize.width), panelHeight: Double(panelSize.height),
                                     iconSize: metrics.iconSize, amplitude: magnifying ? appearance.magnification.amplitude : 0,
                                     gap: metrics.itemGap, padding: metrics.padding, rowGap: metrics.rowGap,
                                     edgeOffset: behaviour.edgeOffset, pointer: pointer, hiddenOffset: hidden))
    }

    // MARK: Body

    public var body: some View {
        GeometryReader { geo in
            scene(size: geo.size)
        }
        .environment(\.colorScheme, palette.colorScheme)
        .environment(\.harborAccessibility, accessibilityOptions)
    }

    /// The whole dock scene for a panel of `size` (split out of `body` to keep
    /// type-checking fast).
    @ViewBuilder private func scene(size: CGSize) -> some View {
        let rowMode = store.space(forDisplay: displayID).layout.rowMode
        let rows = visibleRows(fittingRows(rowMode: rowMode), rowMode: rowMode)
        let metrics = fittedMetrics(rows: rows, rowMode: rowMode)
        let layout = sceneLayout(rows: rows, metrics: metrics)
        let style = DockTileStyle(appearance: appearance, palette: palette, metrics: metrics, position: position,
                                  isEditing: store.isEditing, reduceMotion: reduceMotion)

        let stack = ZStack(alignment: .topLeading) {
            dockBody(layout: layout, metrics: metrics)

            // Rows keyed by shelf, not position: the widget row appearing above the
            // apps (hover) must not rebuild the app icons.
            ForEach(Array(rows.enumerated()), id: \.element.first?.shelf) { r, row in
                ForEach(Array(row.enumerated()), id: \.element.id) { i, entry in
                    if layout.items.indices.contains(r), layout.items[r].indices.contains(i) {
                        itemView(entry: entry, row: r, index: i, rect: layout.items[r][i], scale: layout.scales[r][i],
                                 style: style, layout: layout, rows: rows)
                    }
                }
            }

            topperLayer(layout: layout, rows: rows, metrics: metrics)
            tooltip(layout: layout, rows: rows)
            popupLayer(layout: layout, rows: rows)
            editToolbar(layout: layout)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // VoiceOver: one "Dock" container; pop-ups first, then the edit tools,
        // then the items in dock order (sort priorities on each layer).
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dock")
        .accessibilityActions { dockAccessibilityActions }
        .onKeyPress(phases: [.down, .repeat]) { press in handleKey(press, rows: rows) }
        .coordinateSpace(name: DockCoordinateSpace.panel)
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .named(DockCoordinateSpace.panel)) { phase in
            switch phase {
            case .active(let p): model.pointer = p
            case .ended: model.pointer = nil; model.scheduleClosePreviews()
            }
        }
        .animation(reduceMotion ? nil : DesignTokens.Motion.magnify, value: layout)
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : DesignTokens.Motion.reveal, value: bridge.isRevealed)

        // Observers live in a separate expression to keep type-checking fast.
        observingChanges(stack, layout: layout, rows: rows, size: size)
    }

    private func observingChanges<V: View>(_ content: V, layout: DockSceneLayout, rows: [[DockEntry]], size: CGSize) -> some View {
        content
        // The action is `@Sendable` in the macOS 15+ SDK; it runs on the main thread.
        .onPreferenceChange(InteractiveRegionsKey.self) { regions in
            MainActor.assumeIsolated { floatingRegions = regions }
        }
        .onChange(of: regions(layout: layout), initial: true) { _, new in bridge.report(regions: new) }
        .onChange(of: pinnedOpen, initial: true) { _, new in bridge.report(pinnedOpen: new) }
        .onChange(of: hoveredEntryID(layout: layout, rows: rows)) { _, newID in
            handleHoverChange(newID, rows: rows)
        }
        .onChange(of: store.attention, initial: true) { _, new in
            model.syncAttention(behaviour.bounceOnAttention ? new : [])
        }
        .onChange(of: store.runningApps) { _, _ in settleLaunchBounces(rows: rows) }
        // A panel that sent you to another app (Agents → a terminal) gets out of the way.
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
            if case .extensionPanel? = model.popup { returnKeyOnPopupClose = false; model.close() }
        }
        .onChange(of: size, initial: true) { _, s in measuredSize = s }
        .onChange(of: store.isEditing) { _, editing in editingChanged(editing) }
        .onChange(of: bridge.cancelRequests) { _, _ in handleEscape() }
        .onChange(of: model.popup != nil, initial: true) { _, open in bridge.hasOpenPopup = open }
        .onChange(of: model.popup) { old, new in popupChanged(from: old, to: new) }
        .onChange(of: bridge.outsideClicks) { _, _ in returnKeyOnPopupClose = false; model.close() }
        .onChange(of: bridge.keyboardFocusRequests) { _, _ in beginKeyboardFocus(rows: rows) }
        .onChange(of: bridge.keyboardFocusEnds) { _, _ in model.keyboardActive = false; focusedItem = nil }
        .onChange(of: bridge.pointerInside) { _, inside in
            // The panel stops receiving events once the pointer leaves the
            // dock, so hover-ended may never arrive; the host tells us instead.
            if !inside { model.pointer = nil; model.scheduleClosePreviews(); model.hoverWidget(nil) }
        }
        .sheet(isPresented: $model.showingGallery) {
            WidgetGallerySheet(store: store, registry: registry, isPresented: $model.showingGallery)
        }
    }

    /// A transient widget (Dictation listening) keeps an auto-hiding dock shown,
    /// so the microphone is never live without the dock saying so.
    private var pinnedOpen: Bool { store.isEditing || model.isPinnedOpen || !store.transientWidgets.isEmpty }

    private func regions(layout: DockSceneLayout) -> [CGRect] {
        let hovering = model.pointer != nil
        // Hovered: the body and the (magnified) tiles only, so clicks on empty space
        // above the dock reach the app underneath.
        var all = (hovering ? layout.hoverRegions : [layout.restingBody]).map(\.cgRect)
        if store.isEditing || model.popup != nil { all.append(contentsOf: floatingRegions) }
        return all
    }

    // MARK: Slab

    @ViewBuilder private func dockBody(layout: DockSceneLayout, metrics: DockGeometry.Metrics) -> some View {
        let body = layout.body
        GlassBackground(material: appearance.material, tint: appearance.tint, opacity: appearance.glassOpacity,
                        cornerRadius: CGFloat(metrics.cornerRadius), reduceTransparency: appearance.reduceTransparency,
                        increaseContrast: appearance.increaseContrast)
            .frame(width: CGFloat(body.width), height: CGFloat(body.height))
            .position(x: CGFloat(body.midX), y: CGFloat(body.midY))
        // Hit-testable layer for drops onto empty dock space and the dock's own menu.
        Color.clear
            .contentShape(RoundedRectangle(cornerRadius: CGFloat(metrics.cornerRadius), style: .continuous))
            .frame(width: CGFloat(body.width), height: CGFloat(body.height))
            .position(x: CGFloat(body.midX), y: CGFloat(body.midY))
            .contextMenu { dockMenu }
            .onDrop(of: DockDropSupport.dockAcceptedTypes, isTargeted: $model.isDropTargetingDock) { providers in
                handleDockDrop(providers)
            }
            // The container carries the label and the dock menu's actions.
            .accessibilityHidden(true)
    }

    @ViewBuilder private var dockMenu: some View {
        Button(store.isEditing ? "Done Editing" : "Edit Dock…") { store.isEditing.toggle() }
        Button("Add Widget…") { presentGallery() }
        Divider()
        let mode = store.space(forDisplay: displayID).layout.rowMode
        Button(mode == .two ? "Use One Row" : "Use Two Rows") { store.setRowMode(mode == .two ? .one : .two) }
        Menu("Position on Screen") {
            ForEach(DockPosition.allCases, id: \.self) { p in
                Button { store.updateBehaviour { $0.position = p } } label: {
                    if p == position { Label(p.rawValue.capitalized, systemImage: "checkmark") } else { Text(p.rawValue.capitalized) }
                }
            }
        }
        Button(behaviour.autoHide == .always ? "Turn Hiding Off" : "Turn Hiding On") {
            store.updateBehaviour { $0.autoHide = $0.autoHide == .always ? .fullScreenOnly : .always }
        }
        let layout = store.appRules
        Button(layout.smartApps ? "Turn Off Suggested Apps" : "Suggest Apps I Use Most") { store.setSmartApps(!layout.smartApps) }
        if layout.smartApps {
            Menu("Suggested Apps") {
                ForEach([4, 6, 8, 10, 12, 15], id: \.self) { n in
                    Button { store.setSuggestedAppCount(n) } label: {
                        if n == layout.suggestedAppCount { Label("\(n)", systemImage: "checkmark") } else { Text("\(n)") }
                    }
                }
                if !layout.hiddenSuggestionKeys.isEmpty {
                    Divider()
                    Button("Suggest Hidden Apps Again") { store.resetHiddenSuggestions() }
                }
            }
        }
        if mode == .two && !position.isVertical {
            Button(behaviour.widgetRowOnHover ? "Always Show Widget Row" : "Show Widget Row on Hover") {
                store.updateBehaviour { $0.widgetRowOnHover.toggle() }
            }
        }
        if !position.isVertical {
            Button(behaviour.compactWidgets ? "Always Show Full Widgets" : "Open Widgets on Hover") {
                store.updateBehaviour { $0.compactWidgets.toggle() }
            }
        }
        Button(appearance.magnification == .off ? "Turn Magnification On" : "Turn Magnification Off") {
            store.updateAppearance { $0.magnification = $0.magnification == .off ? .large : .off }
        }
        if store.settings.spaces.count > 1 {
            Menu("Dock Space") {
                ForEach(store.settings.spaces) { space in
                    Button { store.switchToSpace(space.id) } label: {
                        if space.id == store.activeSpace.id { Label(space.name, systemImage: "checkmark") } else { Text(space.name) }
                    }
                }
            }
        }
        Divider()
        Button("Settings…") { bridge.openSettings?() }
        Toggle("Show Harbor in Menu Bar", isOn: Binding(get: { behaviour.showMenuBarIcon },
                                                        set: { v in store.updateBehaviour { $0.showMenuBarIcon = v } }))
        // Quitting brings the system Dock back (also the way out without the menu bar icon).
        Button("Quit Harbor") { NSApp.terminate(nil) }
    }

    /// Drops on empty dock space: `.app` bundles are pinned and widget previews
    /// dragged from the gallery (`harbor-widget:` payloads) are added.
    private func handleDockDrop(_ providers: [NSItemProvider]) -> Bool {
        let store = self.store
        DockDropSupport.loadURLs(from: providers) { urls in
            for url in urls { if let ref = DockDropSupport.appReference(for: url) { store.pin(ref) } }
        }
        DockDropSupport.loadWidgetPayloads(from: providers) { payloads in
            for payload in payloads { store.add(payload.makeItem()) }
        }
        return true
    }

    private func presentGallery() {
        if let present = bridge.presentGallery { present() } else { model.showingGallery = true }
    }

    // MARK: Items

    @ViewBuilder
    private func itemView(entry: DockEntry, row: Int, index: Int, rect: HarborRect, scale: Double, style: DockTileStyle,
                          layout: DockSceneLayout, rows: [[DockEntry]]) -> some View {
        let isDragged = model.dragging == entry.id
        let dragOffset = dragTranslation(for: entry, rect: rect)
        let hovered = layout.hoveredItem.map { $0.row == row && $0.index == index } ?? false
        // The tooltip and pop-ups sit where the status pill would.
        let showsStatusPill = !(hovered && appearance.showLabelsOnHover) && model.popup?.itemID != entry.id
        let tile = tileContent(entry: entry, rect: rect, scale: scale, style: style, showsStatusPill: showsStatusPill)
            .frame(width: CGFloat(rect.width), height: CGFloat(rect.height))
            .modifier(Wiggle(isOn: store.isEditing && !isDragged, phase: index, reduceMotion: reduceMotion))
            .overlay(alignment: .topLeading) {
                if store.isEditing && entry.item.content.isRemovable && !entry.item.content.isDivider && !entry.isTransient {
                    RemoveBadgeButton(label: registry.displayName(for: entry.item)) { withAnimation { store.remove(entry.id) } }
                        .offset(x: -CGFloat(DockIconDecorationMetrics.removeButtonOutset),
                                y: -CGFloat(DockIconDecorationMetrics.removeButtonOutset))
                }
            }
            .modifier(DockLiftEffect(isDragged: isDragged, isDropTarget: model.dropTargetItem == entry.id, reduceMotion: reduceMotion))
            .overlay {
                if model.keyboardActive && focusedItem == entry.id {
                    DockFocusRing(cornerRadius: CGFloat(min(rect.width, rect.height)) * DesignTokens.Radius.iconRatio)
                }
            }
        // Split in two expressions to keep type-checking fast. Positioned last:
        // `.position` makes a view fill the panel, so hit-testing, the focus
        // ring and the VoiceOver frame must be set up on the tile before it.
        interactions(tile, entry: entry, row: row, index: index, layout: layout, rows: rows)
            .position(x: CGFloat(rect.midX) + dragOffset.width, y: CGFloat(rect.midY) + dragOffset.height)
            .zIndex(isDragged ? 10 : 0)
    }

    private func interactions<V: View>(_ tile: V, entry: DockEntry, row: Int, index: Int,
                                       layout: DockSceneLayout, rows: [[DockEntry]]) -> some View {
        let base = tile
            .contentShape(Rectangle())
            .onTapGesture { activate(entry) }
            .gesture(reorderGesture(entry: entry, row: row, index: index, layout: layout, rows: rows))
            .contextMenu { contextMenu(for: entry) }
            .popover(isPresented: stylePopoverBinding(for: entry), arrowEdge: popoverEdge) {
                WidgetStylePopover(store: store, registry: registry, itemID: entry.id)
            }
            .modifier(FileDropModifier(entry: entry, store: store, model: model, registry: registry))
            .focusable(model.keyboardActive && Self.isKeyboardFocusable(entry.item.content))
            .focused($focusedItem, equals: entry.id)
            .focusEffectDisabled()
        return accessible(base, entry: entry)
    }

    @ViewBuilder
    private func tileContent(entry: DockEntry, rect: HarborRect, scale: Double, style: DockTileStyle, showsStatusPill: Bool) -> some View {
        let size = CGFloat(style.metrics.iconSize * scale)
        switch entry.item.content {
        case .app(let ref):
            DockAppTile(entry: entry, app: ref, size: size, style: style,
                        launchStart: model.launchStarts[entry.id],
                        attentionStart: ref.bundleIdentifier.flatMap { model.attentionStarts[$0] },
                        showsStatusPill: showsStatusPill)
        case .folder(let folder):
            DockFolderTile(folder: folder, size: size, style: style)
                .overlay(alignment: style.edgeAlignment) {
                    if entry.decoration.isRunning && !store.isEditing {
                        RunningIndicator(style: appearance.runningIndicator, color: palette.indicator, isActive: false, position: position)
                            .offset(y: position == .bottom ? CGFloat(style.metrics.indicatorOffset) : 0)
                    }
                }
        case .stack(let stack):
            DockStackTile(stack: stack, size: size, style: style, progress: entry.decoration.progress)
        case .trash:
            DockTrashTile(isFull: store.trashFull, size: size)
                .dockIconStyle(appearance.iconStyle, tint: appearance.tint, isDark: palette.isDark)
        case .divider:
            DockDividerView(length: CGFloat(style.metrics.dividerLength), color: palette.divider, vertical: position.isVertical)
        case .spacer:
            Color.clear
        case .widget(let instance):
            widgetTile(entry: entry, instance: instance, style: style)
        case .extensionItem(let ref):
            extensionItemTile(entry: entry, ref: ref, size: size)
        case .minimizedWindow(let window):
            DockMinimizedWindowTile(window: window, size: size, style: style, provider: store.services.windows)
        case .appOverflow(let overflow):
            DockAppOverflowTile(overflow: overflow, size: size, style: style,
                                badge: appearance.showBadges && !store.isEditing ? DockBadgeText.display(entry.decoration.badge) : nil)
                .overlay(alignment: style.edgeAlignment) {
                    if !store.isEditing {
                        RunningIndicator(style: appearance.runningIndicator, color: palette.indicator, isActive: false, position: position)
                            .offset(y: position == .bottom ? CGFloat(style.metrics.indicatorOffset) : 0)
                    }
                }
        }
    }

    /// An icon-sized item provided by an extension; falls back to a generic glyph
    /// when the extension is disabled or doesn't draw one.
    @ViewBuilder private func extensionItemTile(entry: DockEntry, ref: ExtensionItemReference, size: CGFloat) -> some View {
        if let view = registry.dockItemView(for: entry.item, extensionID: ref.extensionID, kind: ref.kind) {
            view.frame(width: size, height: size)
        } else {
            SquircleShape()
                .fill(Color.gray.opacity(0.35))
                .overlay(Image(systemName: "puzzlepiece.extension").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white))
                .frame(width: size, height: size)
                .accessibilityLabel(Text("\(ref.name) (extension unavailable)"))
        }
    }

    private func widgetTile(entry: DockEntry, instance: WidgetInstance, style: DockTileStyle) -> some View {
        let size = displayedWidgetSize(entry, instance)
        let metrics = style.metrics.widgetMetrics(size)
        let toneSetting = instance.style.tone == .automatic ? appearance.widgetTone : instance.style.tone
        let info = WidgetRenderInfo(size: size, metrics: metrics, tone: toneSetting.resolved(for: appearance.material),
                                    accent: instance.style.accent ?? (appearance.material == .tinted ? appearance.tint : .systemBlue),
                                    isEditing: store.isEditing, isPlaceholder: false, reduceMotion: reduceMotion)
        return registry.widgetView(for: entry.item, render: info)
            .allowsHitTesting(!store.isEditing)
    }

    // MARK: Tooltip

    @ViewBuilder private func tooltip(layout: DockSceneLayout, rows: [[DockEntry]]) -> some View {
        if appearance.showLabelsOnHover || model.keyboardActive, !store.isEditing, model.popup == nil, model.dragging == nil,
           let hit = labelTarget(layout: layout, rows: rows), rows.indices.contains(hit.row), rows[hit.row].indices.contains(hit.index) {
            let entry = rows[hit.row][hit.index]
            if entry.item.content.isMagnifiable {
                let rect = layout.items[hit.row][hit.index]
                anchored(at: farPoint(of: rect, gap: DockIconDecorationMetrics.tooltipGap), alignment: farAlignment) {
                    HarborTooltip(entry.item.displayName, material: appearance.material)
                }
                .id(entry.id)
                // VoiceOver already reads the item's name.
                .accessibilityHidden(true)
                // Canvas: the label fades in 80 ms after the pointer settles.
                .transition(.opacity.animation(reduceMotion ? nil : DesignTokens.Motion.label))
            }
        }
    }

    // MARK: Tile toppers

    /// Extension views sitting on the dock's top edge over their widget (Dictation's
    /// buddy). Bottom dock only, never while editing, and they take no clicks.
    @ViewBuilder private func topperLayer(layout: DockSceneLayout, rows: [[DockEntry]], metrics: DockGeometry.Metrics) -> some View {
        if position == .bottom, !store.isEditing {
            ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                ForEach(Array(row.enumerated()), id: \.element.id) { i, entry in
                    if case .widget = entry.item.content, layout.items.indices.contains(r), layout.items[r].indices.contains(i),
                       let topper = registry.tileTopper(for: entry.item) {
                        anchored(at: CGPoint(x: CGFloat(layout.items[r][i].midX), y: CGFloat(layout.body.minY)), alignment: .bottom) {
                            topper.environment(\.harborTopperScale, CGFloat(metrics.iconSize / 46))
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    // MARK: Pop-ups

    @ViewBuilder private func popupLayer(layout: DockSceneLayout, rows: [[DockEntry]]) -> some View {
        if let popup = model.popup, let found = locate(popup.itemID, layout: layout, rows: rows) {
            let anchor = clampedAnchor(farPoint(of: found.rect, gap: DockIconDecorationMetrics.popupGap), estimatedLength: estimatedLength(popup))
            anchored(at: anchor, alignment: farAlignment) {
                popupContent(popup, entry: found.entry)
                    .dockInteractiveRegion()
                    .onHover { inside in if inside { model.keepPreviewsOpen() } else { model.scheduleClosePreviews() } }
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: unitAnchor)))
            .zIndex(20)
            .accessibilitySortPriority(3)
        }
    }

    @ViewBuilder private func popupContent(_ popup: DockInteractionModel.Popup, entry: DockEntry) -> some View {
        let keyboard = model.keyboardActive || popupHoldsKey
        switch popup {
        case .folder:
            if case .folder(let folder) = entry.item.content {
                FolderPopup(folder: folder, material: appearance.material, runningApps: store.runningApps,
                            onOpen: { app in closePopupOpeningSomething(); open(app, itemID: nil) },
                            onRemoveApp: { app in removeFromFolder(app, folderID: entry.id) },
                            keyboardFocus: keyboard, onClose: { model.close() })
            }
        case .stack:
            if case .stack(let stack) = entry.item.content {
                StackPopup(stack: stack, material: appearance.material, provider: store.services.fileStacks,
                           onOpenFile: { file in closePopupOpeningSomething(); store.services.appControl.openFile(file.path) },
                           onOpenFolder: { closePopupOpeningSomething(); store.services.appControl.openFile((stack.path as NSString).expandingTildeInPath) },
                           onReveal: { file in store.services.appControl.revealInFinder(file.path) },
                           keyboardFocus: keyboard, onClose: { model.close() })
            }
        case .windows(_, let pid):
            // Hover opens previews: they only take the keyboard when the dock already has it.
            // `.id(pid)`: hovering another app must start a fresh pop-up; otherwise
            // SwiftUI keeps the first app's loaded windows (its @StateObject).
            WindowPreviewPopup(appName: entry.item.displayName, pid: pid, material: appearance.material,
                               provider: store.services.windows, permissions: store.services.permissions,
                               onDismiss: { model.close() },
                               keyboardFocus: model.keyboardActive)
                .id(pid)
        case .widgetStyle:
            EmptyView() // shown with a native popover attached to the widget
        case .hoverCard:
            if let card = registry.hoverCard(for: entry.item) {
                HarborPopover(material: appearance.material, cornerRadius: DesignTokens.Radius.folderPopover, padding: 12) { card }
            }
        case .extensionPanel:
            if let panel = registry.dockItemPanel(for: entry.item) {
                HarborPopover(material: appearance.material, cornerRadius: DesignTokens.Radius.folderPopover, padding: 14) { panel }
            }
        case .overflow:
            if case .appOverflow(let overflow) = entry.item.content {
                AppOverflowPopup(overflow: overflow, material: appearance.material, position: position,
                                 runningApps: store.runningApps, badges: store.badges, reduceMotion: reduceMotion,
                                 onOpen: { app in closePopupOpeningSomething(); open(app, itemID: nil) },
                                 onKeepInDock: { app in store.pin(app) },
                                 onQuit: { app in
                                     if let running = store.runningApps.first(where: { $0.matches(app) }) {
                                         store.services.appControl.quit(processID: running.processID, force: false)
                                     }
                                 },
                                 keyboardFocus: keyboard, onClose: { model.close() })
            }
        }
    }

    /// Rough pop-up size along the dock's edge: width for a bottom dock, height
    /// for a side dock (where pop-ups are centred on the icon vertically).
    private func estimatedLength(_ popup: DockInteractionModel.Popup) -> CGFloat {
        if position.isVertical {
            switch popup { case .folder, .overflow, .extensionPanel: return 410; case .stack: return 430; case .windows, .hoverCard: return 240; case .widgetStyle: return 0 }
        }
        switch popup {
        case .folder: return 316; case .stack: return 360; case .windows: return 680; case .widgetStyle: return 0
        case .extensionPanel: return 400
        case .hoverCard: return 300
        case .overflow(let id):
            let count = store.rows(forDisplay: displayID).joined().first { $0.id == id }
                .flatMap { if case .appOverflow(let o) = $0.item.content { return o.apps.count }; return nil } ?? 1
            return count <= AppFanGeometry.maxFanItems ? AppFanGeometry.size(count: count).width : 316
        }
    }

    private func locate(_ id: UUID, layout: DockSceneLayout, rows: [[DockEntry]]) -> (entry: DockEntry, rect: HarborRect)? {
        for (r, row) in rows.enumerated() {
            if let i = row.firstIndex(where: { $0.id == id }), layout.items.indices.contains(r), layout.items[r].indices.contains(i) {
                return (entry: row[i], rect: layout.items[r][i])
            }
        }
        return nil
    }

    // MARK: Edit toolbar

    @ViewBuilder private func editToolbar(layout: DockSceneLayout) -> some View {
        if store.isEditing {
            anchored(at: toolbarAnchor(body: layout.body), alignment: position == .bottom ? .bottom : (position == .left ? .topLeading : .topTrailing)) {
                EditModeToolbar(store: store, registry: registry, onAddWidget: presentGallery)
                    .dockInteractiveRegion()
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: position == .bottom ? .bottom : .top)))
            .zIndex(30)
            .accessibilitySortPriority(2)
        }
    }

    private func toolbarAnchor(body: HarborRect) -> CGPoint {
        switch position {
        case .bottom: return CGPoint(x: body.midX, y: body.minY - 16)
        case .left: return CGPoint(x: body.maxX + 16, y: body.minY)
        case .right: return CGPoint(x: body.minX - 16, y: body.minY)
        }
    }

    // MARK: Geometry helpers

    /// The point just beyond an item on the side away from the screen edge.
    private func farPoint(of rect: HarborRect, gap: Double) -> CGPoint {
        switch position {
        case .bottom: return CGPoint(x: rect.midX, y: rect.minY - gap)
        case .left: return CGPoint(x: rect.maxX + gap, y: rect.midY)
        case .right: return CGPoint(x: rect.minX - gap, y: rect.midY)
        }
    }

    private var farAlignment: Alignment {
        switch position { case .bottom: return .bottom; case .left: return .leading; case .right: return .trailing }
    }

    private var unitAnchor: UnitPoint {
        switch position { case .bottom: return .bottom; case .left: return .leading; case .right: return .trailing }
    }

    private var popoverEdge: Edge {
        switch position { case .bottom: return .top; case .left: return .trailing; case .right: return .leading }
    }

    /// Keeps a pop-up of a given length (along the dock's edge) inside the panel.
    private func clampedAnchor(_ p: CGPoint, estimatedLength l: CGFloat) -> CGPoint {
        if position.isVertical {
            return CGPoint(x: p.x, y: DockGeometry.clampedPopupCenter(Double(p.y), extent: Double(l), panelLength: Double(panelSize.height)))
        }
        return CGPoint(x: DockGeometry.clampedPopupCenter(Double(p.x), extent: Double(l), panelLength: Double(panelSize.width)), y: p.y)
    }

    /// Places content so that its `alignment` edge sits on `point`, at its ideal size.
    private func anchored<C: View>(at point: CGPoint, alignment: Alignment, @ViewBuilder content: () -> C) -> some View {
        Color.clear
            .frame(width: 1, height: 1)
            .overlay(alignment: alignment) { content().fixedSize() }
            .position(point)
    }

    // MARK: Hover

    private func hoveredEntryID(layout: DockSceneLayout, rows: [[DockEntry]]) -> UUID? {
        guard let hit = layout.hoveredItem, rows.indices.contains(hit.row), rows[hit.row].indices.contains(hit.index) else { return nil }
        return rows[hit.row][hit.index].id
    }

    private func handleHoverChange(_ id: UUID?, rows: [[DockEntry]]) {
        // Compact widgets open under the pointer.
        if compactsWidgets {
            let entry = id.flatMap { id in rows.joined().first { $0.id == id } }
            let opens = entry.map { e in e.item.widget.map { $0.size > .small } ?? false } ?? false
            model.hoverWidget(opens ? id : nil)
        }
        // Extension tiles with a hover card (Agents) show it after a short rest.
        if let id, !store.isEditing, let entry = rows.joined().first(where: { $0.id == id }),
           entry.item.content.isWidget || { if case .extensionItem = entry.item.content { return true }; return false }(),
           registry.hoverCard(for: entry.item) != nil {
            model.scheduleHoverCard(itemID: id, delay: 0.35)
            return
        }
        guard let id, behaviour.windowPreviewsOnHover, !store.isEditing,
              let entry = rows.joined().first(where: { $0.id == id }),
              case .app(let ref) = entry.item.content,
              let running = store.runningApps.first(where: { $0.matches(ref) }) else {
            model.cancelPendingPreview()
            if model.showsHoverPopup, id != nil { model.scheduleClosePreviews() }
            return
        }
        model.schedulePreview(itemID: id, pid: running.processID, delay: behaviour.previewHoverDelay)
    }

    // MARK: Pop-up keyboard

    /// Folder and stack pop-ups take the keyboard (the panel becomes key, the
    /// frontmost app stays active) so arrows, Return and Escape work after a
    /// click; closing gives it back. With ⌃F3 focus, closing returns focus to
    /// the item that opened the pop-up.
    private func popupChanged(from old: DockInteractionModel.Popup?, to new: DockInteractionModel.Popup?) {
        switch new {
        case .folder?, .stack?, .overflow?, .extensionPanel?:
            if !model.keyboardActive && !popupHoldsKey && !editingHoldsKey {
                popupHoldsKey = true
                returnKeyOnPopupClose = true
                bridge.requestKeyFocus?()
            }
        case nil:
            if model.keyboardActive, let old {
                Task { @MainActor in focusedItem = old.itemID }
            } else if popupHoldsKey && returnKeyOnPopupClose {
                bridge.endKeyboardFocus?()
            }
            popupHoldsKey = false
            returnKeyOnPopupClose = false
        default:
            break
        }
    }

    private func editingChanged(_ editing: Bool) {
        if editing {
            if !model.keyboardActive && !editingHoldsKey {
                editingHoldsKey = true
                bridge.requestKeyFocus?()
            }
        } else {
            model.close()
            if editingHoldsKey && !model.keyboardActive { bridge.endKeyboardFocus?() }
            editingHoldsKey = false
        }
    }

    /// Closes the pop-up because one of its items is being opened: that app or
    /// file takes the keyboard, so it isn't handed back to the previous app.
    private func closePopupOpeningSomething() {
        returnKeyOnPopupClose = false
        model.close()
    }

    // MARK: Actions

    private func activate(_ entry: DockEntry) {
        guard !store.isEditing else {
            if entry.item.content.isWidget { model.toggle(.widgetStyle(entry.id)); bridge.requestKeyFocus?() }
            return
        }
        switch entry.item.content {
        case .app(let ref):
            if let running = store.runningApps.first(where: { $0.matches(ref) }) {
                switch behaviour.clickAction {
                case .activate:
                    model.close()
                    bringForward(ref, pid: running.processID)
                case .activateOrHide:
                    model.close()
                    if running.isActive { store.services.appControl.hide(processID: running.processID) } else { bringForward(ref, pid: running.processID) }
                case .activateOrMinimize:
                    model.close()
                    if running.isActive { minimizeAll(pid: running.processID) } else { bringForward(ref, pid: running.processID) }
                case .showPreviews:
                    model.toggle(.windows(entry.id, pid: running.processID))
                }
            } else {
                model.close()
                open(ref, itemID: entry.id)
            }
        case .folder:
            model.toggle(.folder(entry.id))
        case .stack:
            model.toggle(.stack(entry.id))
        case .trash:
            model.close()
            store.services.trash.openTrash()
        case .extensionItem(let ref):
            if registry.dockItemPanel(for: entry.item) != nil {
                model.toggle(.extensionPanel(entry.id))
            } else {
                model.close()
                registry.performDockItemAction(for: entry.item, extensionID: ref.extensionID, kind: ref.kind)
            }
        case .minimizedWindow(let window):
            model.close()
            store.restoreMinimizedWindow(window)
        case .appOverflow:
            model.toggle(.overflow(entry.id))
        case .widget where registry.dockItemPanel(for: entry.item) != nil:
            // Widgets with a panel (Agents) open it, like a folder.
            model.toggle(.extensionPanel(entry.id))
        case .widget:
            // Reaches the extension's handleTap / harbor.onTap / manifest onTap when the
            // widget's own view didn't take the click, and for Return / VoiceOver.
            registry.handleTap(for: entry.item)
        case .divider, .spacer:
            break
        }
    }

    /// Opens an app; when `itemID` is given the icon bounces until it has launched.
    private func open(_ app: AppReference, itemID: UUID?) {
        // Under Reduce Motion the tile pulses softly instead of bouncing (BouncingContainer).
        if let itemID, behaviour.bounceOnLaunch { model.startLaunchBounce(itemID) }
        let control = store.services.appControl
        let store = self.store, model = self.model
        Task { @MainActor in
            do {
                try await control.open(app)
                // Opened, but not a regular app (the Apps launcher shows as an overlay):
                // it never appears as running, so stop bouncing once it's had a moment.
                guard let itemID else { return }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if !store.runningApps.contains(where: { $0.matches(app) }) { model.stopLaunchBounce(itemID) }
            } catch {
                if let itemID { model.stopLaunchBounce(itemID) }
                store.reportError("Couldn't open \(app.displayName): \(error.localizedDescription)")
            }
        }
    }

    /// Activates a running app; with "Minimise windows into their app icon" on,
    /// also restores a minimised window when the app has none on screen.
    private func bringForward(_ app: AppReference, pid: Int32) {
        open(app, itemID: nil)
        guard behaviour.minimizeIntoIcon else { return }
        let provider = store.services.windows
        Task.detached(priority: .userInitiated) {
            if let w = MinimizeIntoIcon.windowToRestore(provider.windows(forProcessID: pid), enabled: true) { provider.focus(w) }
        }
    }

    private func minimizeAll(pid: Int32) {
        let provider = store.services.windows
        Task.detached(priority: .userInitiated) {
            for w in provider.windows(forProcessID: pid) where !w.isMinimized { provider.minimize(w) }
        }
        store.refreshMinimizedWindowsSoon()
    }

    private func showWindows(_ entry: DockEntry) {
        guard case .app(let ref) = entry.item.content, let running = store.runningApps.first(where: { $0.matches(ref) }) else { return }
        model.toggle(.windows(entry.id, pid: running.processID))
    }

    /// Stops launch bounces once their app reports it finished launching.
    private func settleLaunchBounces(rows: [[DockEntry]]) {
        for (id, start) in model.launchStarts {
            guard let entry = rows.joined().first(where: { $0.id == id }) else { model.stopLaunchBounce(id); continue }
            if entry.decoration.isRunning && !entry.decoration.isLaunching {
                let elapsed = Date().timeIntervalSince(start)
                let land = BounceAnimation.landingTime(stopRequestedAt: elapsed) - elapsed
                let model = self.model
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(max(0, land) * 1_000_000_000))
                    model.stopLaunchBounce(id)
                }
            }
        }
    }

    private func removeFromFolder(_ app: AppReference, folderID: UUID) {
        store.edit { editor in
            try editor.update(id: folderID) { item in
                if case .folder(var f) = item.content { f.apps.removeAll { $0.key == app.key }; item.content = .folder(f) }
            }
        }
    }

    private func stylePopoverBinding(for entry: DockEntry) -> Binding<Bool> {
        Binding(
            get: { model.popup == .widgetStyle(entry.id) },
            set: { shown in if !shown, model.popup == .widgetStyle(entry.id) { model.close() } }
        )
    }

    // MARK: Reordering

    private func dragTranslation(for entry: DockEntry, rect: HarborRect) -> CGSize {
        guard model.dragging == entry.id, let loc = model.dragLocation else { return .zero }
        // Constrain to the dock's main axis.
        return position.isVertical ? CGSize(width: 0, height: loc.y - CGFloat(rect.midY))
                                   : CGSize(width: loc.x - CGFloat(rect.midX), height: 0)
    }

    private func reorderGesture(entry: DockEntry, row: Int, index: Int, layout: DockSceneLayout, rows: [[DockEntry]]) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(DockCoordinateSpace.panel))
            .onChanged { value in
                // Only items placed in this Space move (kept apps are shared by every Space).
                guard !entry.isTransient, !entry.item.content.isTrash,
                      store.space(forDisplay: displayID).layout.shelf(containing: entry.id) != nil else { return }
                if model.dragging == nil { model.close(); model.dragging = entry.id }
                model.dragLocation = value.location
            }
            .onEnded { value in
                defer { withAnimation(DesignTokens.Motion.hover) { model.dragging = nil; model.dragLocation = nil } }
                guard model.dragging == entry.id else { return }
                let p = (x: Double(value.location.x), y: Double(value.location.y))
                let insertion = layout.insertionIndex(row: row, excluding: index, pointer: p, position: position)
                let others = rows[row].enumerated().filter { $0.offset != index }.map(\.element)
                // Translate the row position into an index on the item's own shelf.
                let destination = others.prefix(insertion).filter { $0.shelf == entry.shelf && !$0.isTransient && store.space(forDisplay: displayID).layout.shelf(containing: $0.id) != nil }.count
                withAnimation(DesignTokens.Motion.hover) { store.move(entry.id, to: destination) }
            }
    }

    // MARK: Context menus

    @ViewBuilder private func contextMenu(for entry: DockEntry) -> some View {
        switch entry.item.content {
        case .app(let ref):
            appMenu(entry: entry, ref: ref)
        case .folder:
            Button("Open") { model.toggle(.folder(entry.id)) }
            Divider()
            Button("Remove from Dock", role: .destructive) { store.remove(entry.id) }
        case .stack(let stack):
            Button("Open \u{201C}\(stack.name)\u{201D}") { store.services.appControl.openFile((stack.path as NSString).expandingTildeInPath) }
            Divider()
            Section("View Content as") {
                ForEach(StackDisplay.allCases, id: \.self) { d in
                    Button { updateStack(entry.id) { $0.display = d } } label: {
                        if stack.display == d { Label(d.rawValue.capitalized, systemImage: "checkmark") } else { Text(d.rawValue.capitalized) }
                    }
                }
            }
            Menu("Sort by") {
                ForEach(StackSort.allCases, id: \.self) { s in
                    Button { updateStack(entry.id) { $0.sort = s } } label: {
                        if stack.sort == s { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                    }
                }
            }
            Divider()
            Button("Remove from Dock", role: .destructive) { store.remove(entry.id) }
        case .trash:
            Button("Open") { store.services.trash.openTrash() }
            Button("Empty Trash") {
                let trash = store.services.trash
                Task { @MainActor in
                    do { try await trash.emptyTrash() } catch { store.reportError("Couldn't empty the Trash: \(error.localizedDescription)") }
                }
            }
            .disabled(!store.trashFull)
        case .widget where entry.isTransient:
            // Shown for a while by its extension: nothing to resize, edit or remove.
            Text(registry.displayName(for: entry.item))
        case .widget(let w):
            Text(registry.displayName(for: entry.item))
            Menu("Size") {
                ForEach(WidgetSize.allCases, id: \.self) { s in
                    Button { store.edit { try $0.setWidgetSize(id: entry.id, s) } } label: {
                        if w.size == s { Label(s.displayName, systemImage: "checkmark") } else { Text(s.displayName) }
                    }
                }
            }
            Button("Edit Widget…") { model.toggle(.widgetStyle(entry.id)); bridge.requestKeyFocus?() }
            Divider()
            Button("Remove from Dock", role: .destructive) { store.remove(entry.id) }
        case .divider, .spacer:
            Button("Remove", role: .destructive) { store.remove(entry.id) }
        case .extensionItem(let ref):
            Text(ref.name)
            Divider()
            Button("Remove from Dock", role: .destructive) { store.remove(entry.id) }
        case .appOverflow(let overflow):
            Text("More Open Apps")
            ForEach(overflow.apps, id: \.key) { app in
                Button(app.displayName) { open(app, itemID: nil) }
            }
            Divider()
            let limit = store.appRules.maxRunningApps
            Menu("Open Apps Shown in Dock") {
                ForEach([0, 2, 3, 4, 5, 6, 8, 10, 15], id: \.self) { n in
                    Button { store.setMaxRunningApps(n) } label: {
                        if n == limit { Label(n == 0 ? "None" : "\(n)", systemImage: "checkmark") } else { Text(n == 0 ? "None" : "\(n)") }
                    }
                }
            }
        case .minimizedWindow(let window):
            Text(window.title)
            Button("Restore") { store.restoreMinimizedWindow(window) }
            Button("Close Window") {
                store.services.windows.close(window.window)
                store.refreshMinimizedWindowsSoon()
            }
        }
    }

    @ViewBuilder private func appMenu(entry: DockEntry, ref: AppReference) -> some View {
        let running = store.runningApps.first(where: { $0.matches(ref) })
        Text(ref.displayName)
        if let running {
            Button("Show All Windows") { model.toggle(.windows(entry.id, pid: running.processID)) }
        } else {
            Button("Open") { open(ref, itemID: entry.id) }
        }
        // Shortcut hints follow the system Dock (⌘N, ⌘H, ⌘Q, ⌥⌘⎋); they only act while the menu is open.
        Button("New Window") { openNewWindow(ref, running: running) }
            .keyboardShortcut("n", modifiers: .command)
        Divider()
        // Canvas: "Options" is a section header, not a submenu.
        Section("Options") {
            if entry.isTransient {
                Button("Keep in Dock") { store.pin(ref) }
                if entry.isSuggested { Button("Don't Suggest") { store.hideSuggestion(ref) } }
            } else {
                Button("Remove from Dock") { store.remove(entry.id) }
            }
            if let path = store.services.appControl.path(for: ref) {
                Button("Show in Finder") { store.services.appControl.revealInFinder(path) }
            }
        }
        if let running {
            Divider()
            if running.isHidden {
                Button("Show") { store.services.appControl.unhide(processID: running.processID) }
            } else {
                Button("Hide") { store.services.appControl.hide(processID: running.processID) }
                    .keyboardShortcut("h", modifiers: .command)
            }
            Button("Quit") { store.services.appControl.quit(processID: running.processID, force: false) }
                .keyboardShortcut("q", modifiers: .command)
            Button("Force Quit", role: .destructive) { store.services.appControl.quit(processID: running.processID, force: true) }
                .keyboardShortcut(.escape, modifiers: [.command, .option])
        }
    }

    /// "New Window": the app's own New Window menu item, or a launch/reopen.
    private func openNewWindow(_ app: AppReference, running: RunningAppInfo?) {
        let control = store.services.appControl
        Task { @MainActor in
            do { try await control.openNewWindow(app, processID: running?.processID) }
            catch { store.reportError("Couldn't open a new \(app.displayName) window: \(error.localizedDescription)") }
        }
    }

    private func updateStack(_ id: UUID, _ body: @escaping (inout FileStack) -> Void) {
        store.edit { editor in
            try editor.update(id: id) { item in
                if case .stack(var s) = item.content { body(&s); item.content = .stack(s) }
            }
        }
    }

    // MARK: Accessibility

    /// VoiceOver for one dock item: the name as the label, live state as the
    /// value, Return/VO-Space opens it, and the rest as named actions.
    private func accessible<V: View>(_ view: V, entry: DockEntry) -> some View {
        let content = entry.item.content
        let spoken = spokenDescription(for: entry)
        return view
            .accessibilityElement(children: content.isWidget ? .contain : .ignore)
            .accessibilityLabel(spoken.label)
            .accessibilityValue(spoken.value)
            .accessibilityAddTraits(content.isWidget ? [] : .isButton)
            .accessibilityAction { activate(entry) }
            .accessibilityActions { itemActions(for: entry) }
            .accessibilitySortPriority(1)
    }

    private func spokenDescription(for entry: DockEntry) -> DockItemSpokenDescription {
        var widgetName: String?
        if case .widget(let w) = entry.item.content {
            widgetName = registry.widgetCatalog.first { $0.extensionID == w.extensionID && $0.contribution.kind == w.kind }?.contribution.name
        }
        return DockItemSpokenDescription(entry: entry, widgetName: widgetName, trashFull: store.trashFull)
    }

    /// Named actions (VO-Command-Space), mirroring the item's context menu and
    /// edit mode, so nothing needs a pointer.
    @ViewBuilder private func itemActions(for entry: DockEntry) -> some View {
        let content = entry.item.content
        if case .app(let ref) = content {
            if let running = store.runningApps.first(where: { $0.matches(ref) }) {
                Button("Show Windows") { showWindows(entry) }
                Button(running.isHidden ? "Show" : "Hide") {
                    if running.isHidden { store.services.appControl.unhide(processID: running.processID) }
                    else { store.services.appControl.hide(processID: running.processID) }
                }
                Button("Quit") { store.services.appControl.quit(processID: running.processID, force: false) }
            }
            if entry.isTransient { Button("Keep in Dock") { store.pin(ref) } }
        }
        if case .trash = content, store.trashFull {
            Button("Empty Trash") {
                let trash = store.services.trash
                Task { @MainActor in
                    do { try await trash.emptyTrash() } catch { store.reportError("Couldn't empty the Trash: \(error.localizedDescription)") }
                }
            }
        }
        if case .widget = content, !store.isEditing {
            Button("Edit Widget") { model.toggle(.widgetStyle(entry.id)); bridge.requestKeyFocus?() }
        }
        if store.isEditing {
            if canMove(entry, by: -1) { Button(position.isVertical ? "Move Up" : "Move Left") { moveFromKeyboard(entry, by: -1) } }
            if canMove(entry, by: 1) { Button(position.isVertical ? "Move Down" : "Move Right") { moveFromKeyboard(entry, by: 1) } }
            if content.isRemovable && !entry.isTransient { Button("Remove from Dock") { removeFromKeyboard(entry) } }
        }
        Button(store.isEditing ? "Done Editing" : "Edit Dock") { store.isEditing.toggle() }
    }

    /// The dock menu's commands, on the dock container.
    @ViewBuilder private var dockAccessibilityActions: some View {
        Button(store.isEditing ? "Done Editing" : "Edit Dock") { store.isEditing.toggle() }
        Button("Add Widget") { presentGallery() }
        Button("Settings") { bridge.openSettings?() }
    }

    /// Announces a change VoiceOver wouldn't otherwise read (a reorder, a removal).
    private func announce(_ text: String) {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    // MARK: Keyboard

    /// Items that take keyboard focus (not dividers or spacers).
    static func isKeyboardFocusable(_ content: DockItemContent) -> Bool {
        switch content { case .divider, .spacer: return false; default: return true }
    }

    private func focusableRows(_ rows: [[DockEntry]]) -> [[UUID]] {
        rows.map { $0.filter { Self.isKeyboardFocusable($0.item.content) }.map(\.id) }
    }

    /// ⌃F3: focus the frontmost app's icon if it's in the dock, else the first item.
    private func beginKeyboardFocus(rows: [[DockEntry]]) {
        model.keyboardActive = true
        let ids = focusableRows(rows)
        let active = rows.joined().first { $0.decoration.isActive && Self.isKeyboardFocusable($0.item.content) }?.id
        let target = active ?? DockKeyboardNavigation.target(from: nil, step: .next, rows: ids)
        // Focus can only land once the items have become focusable (next pass).
        Task { @MainActor in focusedItem = target }
    }

    /// The item whose name label shows: the hovered one, else the keyboard-focused one.
    private func labelTarget(layout: DockSceneLayout, rows: [[DockEntry]]) -> (row: Int, index: Int)? {
        if let hit = layout.hoveredItem { return hit }
        guard model.keyboardActive, let id = focusedItem else { return nil }
        for (r, row) in rows.enumerated() {
            if let i = row.firstIndex(where: { $0.id == id }) { return (row: r, index: i) }
        }
        return nil
    }

    /// Arrows move focus (⌥-arrows reorder in edit mode), Return and Space open,
    /// Delete removes in edit mode, Escape closes a pop-up, then edit mode, then
    /// gives the keyboard back.
    private func handleKey(_ press: KeyPress, rows: [[DockEntry]]) -> KeyPress.Result {
        guard model.keyboardActive else { return .ignored }
        let focused = focusedItem.flatMap { id in rows.joined().first { $0.id == id } }
        let arrows: [KeyEquivalent: DockKeyboardNavigation.Arrow] = [.leftArrow: .left, .rightArrow: .right, .upArrow: .up, .downArrow: .down]
        if let arrow = arrows[press.key] {
            let step = DockKeyboardNavigation.step(for: arrow, position: position)
            if store.isEditing, press.modifiers.contains(.option), let focused, step == .previous || step == .next {
                moveFromKeyboard(focused, by: step == .previous ? -1 : 1)
            } else {
                focusedItem = DockKeyboardNavigation.target(from: focusedItem, step: step, rows: focusableRows(rows))
            }
            return .handled
        }
        switch press.key {
        case .return, .space:
            guard let focused else { return .ignored }
            activate(focused)
            return .handled
        case .delete, .deleteForward:
            guard store.isEditing, let focused, focused.item.content.isRemovable, !focused.isTransient else { return .ignored }
            let ids = focusableRows(rows)
            let next = DockKeyboardNavigation.target(from: focused.id, step: .next, rows: ids)
            removeFromKeyboard(focused)
            focusedItem = next == focused.id ? DockKeyboardNavigation.target(from: focused.id, step: .previous, rows: ids) : next
            return .handled
        case .escape:
            handleEscape()
            return .handled
        default:
            return .ignored
        }
    }

    /// Escape closes a pop-up, then edit mode, then gives the keyboard back.
    private func handleEscape() {
        if model.popup != nil { model.close() }
        else if store.isEditing { store.isEditing = false }
        else if model.keyboardActive { model.keyboardActive = false; focusedItem = nil; bridge.endKeyboardFocus?() }
    }

    /// The item's index and its shelf's size, for keyboard/VoiceOver reordering.
    private func shelfPosition(_ entry: DockEntry) -> (index: Int, count: Int)? {
        guard !entry.isTransient else { return nil }
        let layout = store.space(forDisplay: displayID).layout
        guard let (shelf, index) = layout.shelf(containing: entry.id) else { return nil }
        return (index, layout[shelf].count)
    }

    private func canMove(_ entry: DockEntry, by delta: Int) -> Bool {
        guard let p = shelfPosition(entry) else { return false }
        return DockKeyboardNavigation.reorderDestination(from: p.index, count: p.count, by: delta) != nil
    }

    private func moveFromKeyboard(_ entry: DockEntry, by delta: Int) {
        guard let p = shelfPosition(entry),
              let to = DockKeyboardNavigation.reorderDestination(from: p.index, count: p.count, by: delta) else { return }
        withAnimation(reduceMotion ? nil : DesignTokens.Motion.hover) { store.move(entry.id, to: to) }
        announce("\(entry.item.displayName), position \(to + 1) of \(p.count)")
    }

    private func removeFromKeyboard(_ entry: DockEntry) {
        store.remove(entry.id)
        announce("Removed \(entry.item.displayName)")
    }
}

/// Accepts files dropped on an app (open with), a folder (add apps), Trash (move to Trash),
/// or a widget / extension item whose extension takes drops (`ExtensionRegistry.handleDrop`).
private struct FileDropModifier: ViewModifier {
    let entry: DockEntry
    @ObservedObject var store: DockStore
    @ObservedObject var model: DockInteractionModel
    let registry: ExtensionRegistry

    @ViewBuilder func body(content: Content) -> some View {
        switch entry.item.content {
        case .app, .trash, .folder:
            content.onDrop(of: DockDropSupport.acceptedTypes, isTargeted: targeted) { providers in
                DockDropSupport.loadURLs(from: providers) { urls in handle(urls) }
                return true
            }
        case .widget, .extensionItem:
            // Always the same modifier (no if/else): switching branches would change the tile's
            // view identity, rebuilding the widget (reloading a web widget, resetting its state)
            // every time edit mode toggles. Not accepting = no drag types.
            let accepts = !store.isEditing && registry.acceptsDrop(for: entry.item)
            content.onDrop(of: accepts ? DockDropSupport.acceptedTypes : [], isTargeted: targeted) { providers in
                guard accepts else { return false }
                let item = entry.item
                DockDropSupport.loadURLs(from: providers) { urls in
                    if !urls.isEmpty { registry.handleDrop(urls: urls, for: item) }
                }
                return true
            }
        default:
            content
        }
    }

    private var targeted: Binding<Bool> {
        Binding(get: { model.dropTargetItem == entry.id },
                set: { on in
                    if on { model.dropTargetItem = entry.id } else if model.dropTargetItem == entry.id { model.dropTargetItem = nil }
                })
    }

    @MainActor private func handle(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        switch entry.item.content {
        case .app(let ref):
            let control = store.services.appControl
            Task { @MainActor in
                do { try await control.open(files: urls.map(\.path), with: ref) }
                catch { store.reportError("\(ref.displayName) couldn't open those files.") }
            }
        case .trash:
            do { try store.services.trash.moveToTrash(urls.map(\.path)) }
            catch { store.reportError("Couldn't move to Trash: \(error.localizedDescription)") }
        case .folder:
            let apps = urls.compactMap(DockDropSupport.appReference(for:))
            store.edit { editor in
                try editor.update(id: entry.id) { item in
                    if case .folder(var f) = item.content {
                        for a in apps where !f.apps.contains(where: { $0.key == a.key }) { f.apps.append(a) }
                        item.content = .folder(f)
                    }
                }
            }
        default:
            break
        }
    }
}

/// Drag lift and file-drop highlight for a dock tile (States board): a dragged
/// icon lifts (scale 1.1, −6°, `0 14px 18px` shadow); a drop target glows blue
/// and grows slightly (scale 1.15).
private struct DockLiftEffect: ViewModifier {
    let isDragged: Bool
    let isDropTarget: Bool
    /// Reduce Motion: no tilt and no spring; the lift and glow just appear.
    var reduceMotion = false

    func body(content: Content) -> some View {
        content
            .shadow(color: DesignTokens.Colors.accent.opacity(isDropTarget ? 0.95 : 0), radius: 5)
            .scaleEffect(isDragged ? 1.1 : (isDropTarget ? 1.15 : 1))
            .rotationEffect(.degrees(isDragged && !reduceMotion ? -6 : 0))
            .shadow(color: .black.opacity(isDragged ? 0.35 : 0), radius: 9, y: 14)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.72), value: isDragged)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isDropTarget)
    }
}
