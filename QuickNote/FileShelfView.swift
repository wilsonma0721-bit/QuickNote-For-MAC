//
//  FileShelfView.swift
//  QuickNote
//
//  臨時工作區 — Finder 式列表檢視（原生 NSTableView）：
//  ・單擊 = 選中（整列高亮；Cmd 多選、Shift 連選由表格原生支援；點空白取消）
//  ・雙擊 = 用系統預設 App 開啟
//  ・拖出 = 複製（draggingSourceOperationMask 只宣告 .copy，
//    不實作任何 drag-end 移除邏輯 → 工作區原檔永遠保留）
//  ・Delete / Backspace（列表取得焦點時）= 選中檔案送入廢紙簍
//  ・欄位：圖示、檔名、大小、修改時間；懸停與選中有明確視覺回饋
//

import AppKit
import Carbon.HIToolbox   // kVK_Delete / kVK_Return 等按鍵常數
import Quartz             // QLPreviewPanel
import QuickLookThumbnailing

final class FileShelfView: NSView {

    fileprivate let tableView = ShelfTableView()
    private let scrollView = NSScrollView()

    /// 框選覆蓋層：掛在本視圖頂層（scrollView 之上），純 CALayer 零延遲繪製，
    /// 不受 NSTableView 動態重排 NSTableRowView 遮擋
    fileprivate let marqueeLayer: CALayer = {
        let l = CALayer()
        l.borderWidth = 1
        l.isHidden = true
        l.zPosition = 1000
        return l
    }()
    /// 正在原地重命名（ClipView 據此放行文字編輯點擊）
    fileprivate var isRenamingActive: Bool { activeRenameField != nil }
    private let emptyLabel = NSTextField(labelWithString: "")
    private var store = FileShelfStore.shared
    private var nameColumn: NSTableColumn?
    private var sizeColumn: NSTableColumn?
    private var dateColumn: NSTableColumn?
    private var languageObserver: NSObjectProtocol?

    /// 顯示順序：新進的排最上面
    private var displayItems: [FileShelfStore.Item] = []

    /// 查找過濾詞（Finder 式）：非空時只顯示檔名包含關鍵字的條目；設 nil 還原全部。
    /// 同詞去重：查找開著時筆記區每打一字不再觸發列表全量刷新
    var onArchive: (() -> Void)?
    var onDropHover: (() -> Void)?
    var onDropExit: (() -> Void)?
    var onDropAccepted: (() -> Void)?
    var onDragOut: (() -> Void)?
    var onEmpty: (() -> Void)?

    var filterKeyword: String? {
        didSet {
            guard filterKeyword != oldValue else { return }
            reload()
            // 過濾把預覽中的檔案隱藏了 → 一併關預覽（不搶焦點）
            if filterKeyword?.isEmpty == false,
               QuickLookController.shared.isPreviewVisible,
               selectedURLs().isEmpty {
                QuickLookController.shared.closePreviewIfOpen(restoreFocus: false)
            }
        }
    }

    /// 目前實際顯示的條目（過濾後）；清空操作據此避免誤刪被隱藏檔案
    var visibleItems: [FileShelfStore.Item] { displayItems }
    /// 縮圖快取（NSCache 自動內存壓力回收；上限 200 條防無限增長）
    private let thumbnailCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 200
        return c
    }()
    /// 檔案大小/修改日期的內存快取（避免滾動時同步 stat 掉幀）
    private var metaCache: [String: (size: Int64, modified: Date)] = [:]
    /// 已發過縮圖請求的檔案（生成失敗者不再反覆 IPC）
    private var thumbnailRequested: Set<String> = []
    /// 刪除檔案後要自動遞選的目標行號（刪除前記錄）
    private var pendingSelectionAfterDelete: Int?

    // MARK: 原地重命名狀態
    /// 目前正在原地重命名的檔案內部名稱（跨 reload / 失焦定位）
    private var editingItemFileName: String?
    private weak var activeRenameField: NSTextField?
    private var isCancellingRename = false
    /// 重命名完成後在 reload() 中優先恢復選中的新 fileName
    private var pendingSelectedFileNameAfterRename: String?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setup()
        layer?.addSublayer(marqueeLayer)
        refreshMarqueeColors()
        tableView.shelfContainer = self
        bindStore()
        applyLocalization()
        languageObserver = NotificationCenter.default.addObserver(
            forName: .quickNoteLanguageDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.applyLocalization()
        }
    }

    func switchWorkspace() {
        QuickLookController.shared.closePreviewIfOpen(restoreFocus: false)
        if isRenamingActive { window?.makeFirstResponder(tableView) }
        store.onChange = nil
        tableView.deselectAll(nil)
        quickLookStartURL = nil
        pendingSelectionAfterDelete = nil
        pendingSelectedFileNameAfterRename = nil
        metaCache.removeAll()
        thumbnailRequested.removeAll()
        thumbnailCache.removeAllObjects()
        store = FileShelfStore.shared
        bindStore()
    }

    private func bindStore() {
        reload()
        store.onChange = { [weak self] in
            self?.reload()
            if self?.store.items.isEmpty == true { self?.onEmpty?() }
        }
    }

    deinit {
        if let languageObserver {
            NotificationCenter.default.removeObserver(languageObserver)
        }
    }

    private func applyLocalization() {
        nameColumn?.title = L10n.shelfColumnName
        sizeColumn?.title = L10n.shelfColumnSize
        dateColumn?.title = L10n.shelfColumnModified
        updateEmptyLabel()
    }

    private func updateEmptyLabel() {
        if let kw = filterKeyword, !kw.isEmpty {
            emptyLabel.stringValue = L10n.shelfNoMatches(keyword: kw)
        } else {
            emptyLabel.stringValue = L10n.shelfEmpty
        }
    }

    fileprivate func refreshMarqueeColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            marqueeLayer.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
            marqueeLayer.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.75).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshMarqueeColors()
    }

    override func layout() {
        super.layout()
        marqueeLayer.frame = marqueeLayer.frame   // 保持錨點；位置由框選邏輯更新
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 容器同樣首擊生效；點擊容器直接把焦點交給列表
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(tableView)
        super.mouseDown(with: event)
    }

    // MARK: - UI

    private func setup() {
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.selectionHighlightStyle = .regular     // Finder 式整列高亮
        tableView.allowsMultipleSelection = true         // Cmd 多選 / Shift 連選
        tableView.allowsEmptySelection = true
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.headerView = nil                       // 極簡：不顯示欄位標題
        tableView.gridStyleMask = []
        tableView.floatsGroupRows = false

        let nameCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn = nameCol
        nameCol.title = L10n.shelfColumnName
        nameCol.minWidth = 80
        nameCol.resizingMask = .autoresizingMask
        let sizeCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn = sizeCol
        sizeCol.title = L10n.shelfColumnSize
        sizeCol.width = 62
        sizeCol.minWidth = 62
        sizeCol.maxWidth = 62
        let dateCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("date"))
        dateColumn = dateCol
        dateCol.title = L10n.shelfColumnModified
        dateCol.width = 104
        dateCol.minWidth = 104
        dateCol.maxWidth = 104
        tableView.addTableColumn(nameCol)
        tableView.addTableColumn(sizeCol)
        tableView.addTableColumn(dateCol)

        tableView.dataSource = self
        tableView.delegate = self   // 拖出會話回呼（willBegin/ended）也走此 delegate
        tableView.target = self
        tableView.doubleAction = #selector(openClickedRow)   // 雙擊才開啟

        // 拖出：只允許「複製」，本機與外部 App 皆然
        tableView.setDraggingSourceOperationMask(.copy, forLocal: true)
        tableView.setDraggingSourceOperationMask(.copy, forLocal: false)
        // 也接受外部檔案拖入收納
        tableView.registerForDraggedTypes(FileShelfStore.dropTypes)
        tableView.draggingDestinationFeedbackStyle = .gap

        // Delete 鍵移除、Return 鍵原地重命名、⌘O/⌘↓ 開啟、Space 預覽
        tableView.onDeleteSelected = { [weak self] in self?.trashSelected() }
        tableView.onRenameSelected = { [weak self] in self?.beginInlineRename() }
        tableView.onOpenSelected = { [weak self] in self?.openSelected() }
        tableView.onCopySelected = { [weak self] in self?.copySelected() }
        tableView.onPasteFiles = {
            // 列表焦點下明確是檔案操作：連純文字也存成 .txt 收納
            _ = FileShelfStore.shared.addFromPasteboard(ignoringText: true)
        }

        // Quick Look 接線
        let ql = QuickLookController.shared
        ql.selectedURLsProvider = { [weak self] in
            guard let self else { return [] }
            let sel = self.selectedURLs()
            // 單選 → 提供整個列表（Finder 式上下鍵瀏覽全部），起始索引由控制器定位
            if sel.count == 1, let first = sel.first {
                self.quickLookStartURL = first
                return self.displayItems.map { self.store.url(for: $0) }
            }
            self.quickLookStartURL = nil
            return sel
        }
        ql.startURLProvider = { [weak self] in self?.quickLookStartURL }
        ql.onNavigate = { [weak self] url in self?.selectRow(for: url) }
        ql.onClosed = { [weak self] in
            guard let self else { return }
            self.window?.makeKeyAndOrderFront(nil)
            self.window?.makeFirstResponder(self.tableView)
        }

        // 右鍵選單
        let menu = NSMenu()
        menu.delegate = self
        tableView.menu = menu

        // 自訂 ClipView：列內 NSTextField 覆蓋 98% 面積且預設不吃首擊，
        // 統一將非重命名狀態的點擊路由給 ShelfTableView（框選/拖出判定在表格內）
        let clip = ShelfClipView()
        clip.tableView = tableView
        scrollView.contentView = clip
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        emptyLabel.font = .systemFont(ofSize: 11)
        emptyLabel.textColor = .tertiaryLabelColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    // MARK: - 資料

    func reload() {
        // 記住目前選中，reload 後還原；重命名後優先選中新檔名
        var selectedNames = Set(tableView.selectedRowIndexes.compactMap {
            displayItems[safe: $0]?.fileName
        })
        if let renamed = pendingSelectedFileNameAfterRename {
            selectedNames = [renamed]
            pendingSelectedFileNameAfterRename = nil
        }
        var items = store.items.reversed() as [FileShelfStore.Item]
        if let kw = filterKeyword, !kw.isEmpty {
            items = items.filter {
                $0.displayName.range(of: kw, options: .caseInsensitive) != nil
            }
        }
        displayItems = items
        // 按「全量條目」裁剪（不能按過濾後子集，否則搜索一次就清光未匹配快取）
        let liveNames = Set(store.items.map(\.fileName))
        metaCache = metaCache.filter { liveNames.contains($0.key) }
        thumbnailRequested.formIntersection(liveNames)
        tableView.reloadData()
        var restored = IndexSet()
        for (i, item) in displayItems.enumerated() where selectedNames.contains(item.fileName) {
            restored.insert(i)
        }

        // 原選中項目已被刪除 → 自動遞選到刪除位置的下一個（刪最後一個則停新末尾）
        if restored.isEmpty, let targetRow = pendingSelectionAfterDelete {
            pendingSelectionAfterDelete = nil
            if !displayItems.isEmpty {
                restored.insert(min(targetRow, displayItems.count - 1))
            }
        }
        pendingSelectionAfterDelete = nil

        tableView.selectRowIndexes(restored, byExtendingSelection: false)
        emptyLabel.isHidden = !displayItems.isEmpty
        updateEmptyLabel()

        if let first = restored.first {
            tableView.scrollRowToVisible(first)
            // 程式化 selectRowIndexes 不觸發 selectionDidChange → 手動同步預覽
            QuickLookController.shared.syncSelectionIfPreviewing(urls: selectedURLs())
        } else if displayItems.isEmpty {
            // 全部刪空且預覽開著 → 一併關閉
            QuickLookController.shared.closePreviewIfOpen()
        }
    }

    /// 大小/時間只 stat 一次進內存快取；列表滾動複用時零磁碟 IO
    private func metadata(for item: FileShelfStore.Item, url: URL) -> (size: Int64, modified: Date) {
        if let cached = metaCache[item.fileName] { return cached }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let meta = (size: Int64(values?.fileSize ?? 0),
                    modified: values?.contentModificationDate ?? item.addedAt)
        metaCache[item.fileName] = meta
        return meta
    }

    // MARK: - Finder 式原地重命名（Inline Rename）

    func beginInlineRename(at specificRow: Int? = nil) {
        let targetRow: Int
        if let r = specificRow, displayItems.indices.contains(r) {
            targetRow = r
        } else if let first = tableView.selectedRowIndexes.first {
            targetRow = first
        } else {
            return
        }
        guard let item = displayItems[safe: targetRow] else { return }

        // 多選狀態下按 Return：收斂為單選目標列再進入編輯（對齊 Finder）
        if tableView.selectedRowIndexes.count != 1 || !tableView.selectedRowIndexes.contains(targetRow) {
            tableView.selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
        }
        tableView.scrollRowToVisible(targetRow)

        guard let cell = tableView.view(atColumn: 0, row: targetRow, makeIfNecessary: true) as? NSTableCellView,
              let tf = cell.textField else { return }

        editingItemFileName = item.fileName
        activeRenameField = tf
        isCancellingRename = false

        tf.stringValue = item.displayName
        tf.lineBreakMode = .byClipping
        tf.isEditable = true
        tf.isSelectable = true
        tf.isBordered = true
        tf.drawsBackground = true
        tf.backgroundColor = .textBackgroundColor
        tf.focusRingType = .exterior

        window?.makeKey()
        window?.makeFirstResponder(tf)

        // 自動選取「不含副檔名的主檔名」；無副檔名或純點開頭檔則全選
        let nsName = item.displayName as NSString
        let ext = nsName.pathExtension
        let stemLength: Int
        if !ext.isEmpty {
            let stem = nsName.deletingPathExtension as NSString
            stemLength = stem.length > 0 ? stem.length : nsName.length
        } else {
            stemLength = nsName.length
        }
        tf.currentEditor()?.selectedRange = NSRange(location: 0, length: stemLength)
    }

    private func resetRenameFieldAppearance(_ tf: NSTextField) {
        tf.isEditable = false
        tf.isSelectable = false
        tf.isBordered = false
        tf.drawsBackground = false
        tf.backgroundColor = .clear
        tf.focusRingType = .none
        tf.lineBreakMode = .byTruncatingMiddle
    }

    @objc private func menuRename() {
        let row = tableView.clickedRow
        guard displayItems[safe: row] != nil else { return }
        beginInlineRename(at: row)
    }

    // MARK: - 動作

    @objc private func openClickedRow() {
        let row = tableView.clickedRow
        guard let item = displayItems[safe: row] else { return }
        NSWorkspace.shared.open(store.url(for: item))
    }

    private func openSelected() {
        for row in tableView.selectedRowIndexes {
            if let item = displayItems[safe: row] {
                NSWorkspace.shared.open(store.url(for: item))
            }
        }
    }

    private func trashSelected() {
        let selectedIndexes = tableView.selectedRowIndexes
        let items = selectedIndexes.compactMap { displayItems[safe: $0] }
        guard !items.isEmpty else { return }
        // 記錄刪除前的第一個選中行號，供 reload() 自動遞選
        pendingSelectionAfterDelete = selectedIndexes.first
        store.remove(items)   // 批量：1 次 persist + 1 次 reload，遞選不被中途消耗
        window?.makeFirstResponder(tableView)      // 焦點留在列表，方向鍵/Space 無縫接續
    }

    /// Cmd+C：選中檔案以檔案 URL 寫入剪貼板（可貼到 Finder / 桌面 / 其他 App）
    func copySelected() {
        let urls = selectedURLs().filter {
            FileManager.default.fileExists(atPath: $0.path)
        }.map { $0.standardizedFileURL }
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
    }

    /// 供面板 Cmd+A 轉發：全選列表列
    func selectAllRows() {
        tableView.selectAll(nil)
    }

    /// 目前選中檔案的 URL（按列表順序）
    func selectedURLs() -> [URL] {
        tableView.selectedRowIndexes.compactMap { displayItems[safe: $0].map { store.url(for: $0) } }
    }

    /// 預覽導航回寫重入鎖：回寫期間不回灌 syncSelection，保住多選集合
    private var isSyncingFromQuickLook = false
    /// 單選開預覽時的起始檔案（控制器據此定位 currentIndex）
    var quickLookStartURL: URL?

    /// 預覽面板左右切換時，回寫列表選中（只滾動+單選回寫，不觸發預覽.items 覆蓋）
    func selectRow(for url: URL) {
        let name = url.lastPathComponent
        guard let i = displayItems.firstIndex(where: { $0.fileName == name }) else { return }
        isSyncingFromQuickLook = true
        tableView.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
        tableView.scrollRowToVisible(i)
        isSyncingFromQuickLook = false
    }

    @objc private func menuOpen() {
        if let item = displayItems[safe: tableView.clickedRow] {
            NSWorkspace.shared.open(store.url(for: item))
        }
    }

    @objc private func menuCopy() {
        // 右鍵落在選中列 → 複製全部選中；否則先選中該列再複製
        if !tableView.selectedRowIndexes.contains(tableView.clickedRow) {
            tableView.selectRowIndexes(IndexSet(integer: tableView.clickedRow),
                                       byExtendingSelection: false)
        }
        copySelected()
    }

    @objc private func menuReveal() {
        let rows = tableView.selectedRowIndexes.contains(tableView.clickedRow)
            ? tableView.selectedRowIndexes
            : IndexSet(integer: tableView.clickedRow)
        let urls = rows.compactMap { displayItems[safe: $0].map { store.url(for: $0) } }
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @objc private func menuRemove() {
        // 右鍵落在選中列 → 移除全部選中；否則只移除該列
        if tableView.selectedRowIndexes.contains(tableView.clickedRow) {
            trashSelected()
        } else if let item = displayItems[safe: tableView.clickedRow] {
            pendingSelectionAfterDelete = tableView.clickedRow
            store.remove([item])
            window?.makeFirstResponder(tableView)
        }
    }
}

// MARK: - NSTableViewDataSource（含拖出 / 拖入）

extension FileShelfView: NSTableViewDataSource {

    func numberOfRows(in tableView: NSTableView) -> Int { displayItems.count }

    /// 拖出時提供檔案 URL；操作遮罩已限定 .copy → 接收端（Finder / 桌面 /
    /// 編輯器 / 對話輸入框）一律以複製接收，工作區不做任何 drag-end 移除。
    func tableView(_ tableView: NSTableView,
                   pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard let item = displayItems[safe: row] else { return nil }
        return store.url(for: item) as NSURL
    }

    /// 外部檔案拖入 → 收納；自己拖自己 → 拒絕（避免重複收納）
    func tableView(_ tableView: NSTableView,
                   validateDrop info: NSDraggingInfo,
                   proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        if (info.draggingSource as? NSTableView) === tableView { return [] }
        let ok = info.draggingPasteboard.availableType(from: FileShelfStore.dropTypes) != nil
        if ok { onDropHover?() }
        return ok ? .copy : []
    }

    func tableView(_ tableView: NSTableView,
                   acceptDrop info: NSDraggingInfo,
                   row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        guard (info.draggingSource as? NSTableView) !== tableView,
              store.addFromPasteboard(info.draggingPasteboard, ignoringText: true) else { onDropExit?(); return false }
        onDropAccepted?()
        return true
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                   endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if !operation.isEmpty { onDragOut?() }
    }
}

// MARK: - NSTableViewDelegate（儲存格與列視圖）

extension FileShelfView: NSTableViewDelegate {

    func tableView(_ tableView: NSTableView,
                   viewFor tableColumn: NSTableColumn?,
                   row: Int) -> NSView? {
        guard let item = displayItems[safe: row] else { return nil }
        let url = store.url(for: item)

        switch tableColumn?.identifier.rawValue {
        case "name":
            let id = NSUserInterfaceItemIdentifier("nameCell")
            let cell = (tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView)
                ?? makeNameCell(id: id)
            cell.textField?.stringValue = item.displayName
            cell.textField?.toolTip = item.displayName
            // 圖示：先類型圖示，QuickLook 縮圖完成後替換（有快取）
            if let cached = thumbnailCache.object(forKey: item.fileName as NSString) {
                cell.imageView?.image = cached
            } else {
                cell.imageView?.image = NSWorkspace.shared.icon(forFile: url.path)
                // 已請求過（含生成失敗）不再重發 IPC
                guard !thumbnailRequested.contains(item.fileName) else { return cell }
                thumbnailRequested.insert(item.fileName)
                let req = QLThumbnailGenerator.Request(fileAt: url,
                                                       size: CGSize(width: 36, height: 36),
                                                       scale: 2,
                                                       representationTypes: .thumbnail)
                let fileName = item.fileName
                QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { [weak self] rep, _ in
                    guard let rep else { return }
                    DispatchQueue.main.async {
                        guard let self, self.store.directory.path == url.deletingLastPathComponent().path else { return }
                        self.thumbnailCache.setObject(rep.nsImage, forKey: fileName as NSString)
                        // 只更新目前仍在畫面上的對應列
                        if let i = self.displayItems.firstIndex(where: { $0.fileName == fileName }),
                           let visible = self.tableView.view(atColumn: 0, row: i, makeIfNecessary: false) as? NSTableCellView {
                            visible.imageView?.image = rep.nsImage
                        }
                    }
                }
            }
            return cell

        case "size":
            let label = makePlainLabel(id: "sizeCell", mono: true)
            let bytes = metadata(for: item, url: url).size
            label.stringValue = ByteCountFormatter.string(fromByteCount: bytes,
                                                          countStyle: .file)
            return label

        case "date":
            let label = makePlainLabel(id: "dateCell", mono: true)
            let mod = metadata(for: item, url: url).modified
            label.stringValue = Self.dateFormatter.string(from: mod)
            return label

        default:
            return nil
        }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ShelfRowView()   // 懸停回饋；選中高亮交给系統（Finder 藍）
    }

    /// 列表換選（含方向鍵）→ 預覽開著就即時跟隨；預覽導航回寫期間跳過（防多選塌縮）
    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isSyncingFromQuickLook else { return }
        QuickLookController.shared.syncSelectionIfPreviewing(urls: selectedURLs())
    }

    // 拖出為 Copy 模式：無任何 drag-end 移除邏輯，原檔永遠保留。
    // 自由懸浮模式下視窗不會自動收起，拖出會話无需额外鎖定。

    private func makeNameCell(id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id

        let icon = NSImageView()
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(icon)
        cell.imageView = icon

        let name = NSTextField(labelWithString: "")
        name.font = .systemFont(ofSize: 11.5)
        name.lineBreakMode = .byTruncatingMiddle
        name.focusRingType = .none
        name.delegate = self   // 原地重命名：Enter/Esc/失焦回呼
        name.translatesAutoresizingMaskIntoConstraints = false
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cell.addSubview(name)
        cell.textField = name

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 17),
            icon.heightAnchor.constraint(equalToConstant: 17),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            name.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            name.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private func makePlainLabel(id: String, mono: Bool) -> NSTextField {
        let identifier = NSUserInterfaceItemIdentifier(id)
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField {
            return reused
        }
        let label = NSTextField(labelWithString: "")
        label.identifier = identifier
        label.font = mono ? .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
                          : .systemFont(ofSize: 10)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm"
        return f
    }()
}

// MARK: - 原地重命名：NSTextFieldDelegate

extension FileShelfView: NSTextFieldDelegate {

    func control(_ control: NSControl, textView: NSTextView,
                 doCommandBy commandSelector: Selector) -> Bool {
        guard control === activeRenameField else { return false }
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            // Enter：焦點交還列表 → 觸發 controlTextDidEndEditing 統一完成
            window?.makeFirstResponder(tableView)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            // Esc：標記取消、還原舊顯示名並交還焦點
            isCancellingRename = true
            if let oldFileName = editingItemFileName,
               let orig = store.items.first(where: { $0.fileName == oldFileName }) {
                control.stringValue = orig.displayName
            }
            window?.makeFirstResponder(tableView)
            return true
        default:
            return false
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let tf = obj.object as? NSTextField,
              tf === activeRenameField,
              let oldFileName = editingItemFileName else { return }

        let proposed = tf.stringValue
        let cancelled = isCancellingRename
        editingItemFileName = nil
        activeRenameField = nil
        isCancellingRename = false
        resetRenameFieldAppearance(tf)

        guard let originalItem = store.items.first(where: { $0.fileName == oldFileName }) else { return }
        if cancelled {
            tf.stringValue = originalItem.displayName
            return
        }

        // Enter 或失焦自動確認（不主動搶回焦點，點筆記區時焦點留在筆記區）
        let oldThumb = thumbnailCache.object(forKey: oldFileName as NSString)
        let oldMeta = metaCache[oldFileName]
        let wasRequested = thumbnailRequested.contains(oldFileName)

        pendingSelectedFileNameAfterRename = oldFileName
        if let updated = store.rename(originalItem, to: proposed) {
            pendingSelectedFileNameAfterRename = updated.fileName
            if updated.fileName != oldFileName {
                if let thumb = oldThumb {
                    thumbnailCache.setObject(thumb, forKey: updated.fileName as NSString)
                    thumbnailCache.removeObject(forKey: oldFileName as NSString)
                }
                if let meta = oldMeta {
                    metaCache[updated.fileName] = meta
                    metaCache.removeValue(forKey: oldFileName)
                }
                if wasRequested {
                    thumbnailRequested.insert(updated.fileName)
                    thumbnailRequested.remove(oldFileName)
                }
                if let newRow = displayItems.firstIndex(where: { $0.fileName == updated.fileName }) {
                    tableView.selectRowIndexes(IndexSet(integer: newRow), byExtendingSelection: false)
                    QuickLookController.shared.syncSelectionIfPreviewing(urls: selectedURLs())
                }
            } else {
                tf.stringValue = updated.displayName
            }
        } else {
            // 清洗後為空或磁碟搬移失敗：無縫還原舊名
            pendingSelectedFileNameAfterRename = nil
            tf.stringValue = originalItem.displayName
            NSSound.beep()
        }
    }
}

// MARK: - 右鍵選單（Finder 行為：右鍵未選中列時先選中它）

extension FileShelfView: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = tableView.clickedRow
        guard displayItems[safe: row] != nil else { return }
        if !tableView.selectedRowIndexes.contains(row) {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        let open = menu.addItem(withTitle: L10n.contextOpen, action: #selector(menuOpen), keyEquivalent: "")
        open.target = self
        let rename = menu.addItem(withTitle: L10n.contextRename, action: #selector(menuRename), keyEquivalent: "")
        rename.target = self
        let reveal = menu.addItem(withTitle: L10n.contextReveal,
                                  action: #selector(menuReveal), keyEquivalent: "")
        reveal.target = self
        let copy = menu.addItem(withTitle: L10n.menuCopy,
                                action: #selector(menuCopy), keyEquivalent: "")
        copy.target = self
        menu.command(Tools.archiveSelection) { [weak self] in self?.onArchive?() }
        menu.addItem(.separator())
        let remove = menu.addItem(withTitle: L10n.contextTrash,
                                  action: #selector(menuRemove), keyEquivalent: "")
        remove.target = self
    }
}

// MARK: - 自訂 ClipView：非重命名狀態的點擊統一路由給表格
//（列內 NSTextField 覆蓋 98% 面積且 acceptsFirstMouse=false 會吞首擊；
//  檔案少時列下方空白落在文檔視圖外，也由此接住）

private final class ShelfClipView: NSClipView {
    weak var tableView: ShelfTableView?

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        guard let tv = tableView else { return hit }
        // 重命名進行中：放行 field editor / 輸入框的正常文字點擊
        if let container = tv.shelfContainer, container.isRenamingActive {
            if let editor = window?.firstResponder as? NSTextView, editor.isFieldEditor {
                return hit
            }
        }
        // 右鍵留給原命中視圖（右鍵選單需要 clickedRow）
        if NSApp.currentEvent?.type == .rightMouseDown { return hit }
        // 左鍵一律路由給表格（框選/點選/拖出判定集中在 ShelfTableView.mouseDown）
        if hit !== tv, hit?.window === self.window {
            return tv
        }
        return hit ?? tv
    }
}

// MARK: - 表格子類：Return 重命名、Rubber-band 框選、防拖出衝突、平滑邊緣自動滾動

private final class ShelfTableView: NSTableView {

    var onDeleteSelected: (() -> Void)?
    var onRenameSelected: (() -> Void)?
    var onOpenSelected: (() -> Void)?
    var onCopySelected: (() -> Void)?
    var onPasteFiles: (() -> Void)?

    /// 頂層框選圖層宿主（FileShelfView）
    weak var shelfContainer: FileShelfView?

    override func draggingExited(_ sender: NSDraggingInfo?) {
        super.draggingExited(sender)
        shelfContainer?.onDropExit?()
    }

    private static let autoScrollZone: CGFloat = 26
    private static let dragThreshold: CGFloat = 3

    // 狀態機式框選（mouseDown/Dragged/Up + .common 計時器，不用阻塞迴圈）
    private enum MarqueeState { case idle, pending, active }
    private var marqueeState: MarqueeState = .idle
    private var marqueeStartDoc: NSPoint = .zero     // 文檔座標（滾動不變）
    private var marqueeStartWin: NSPoint = .zero
    private var marqueeHitRow = -1
    private var marqueeInitialSelection = IndexSet()
    private var marqueeInitialFlags: NSEvent.ModifierFlags = []
    private var marqueeAnchorRow: Int?
    private var scrollTimer: Timer?

    /// 第一下點擊就直接選中（不需先激活視窗再點第二下）
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // 主選單 Edit 的 ⌘C/⌘V key equivalent 會先於 keyDown 攔截，
    // 必須在響應鏈上實作 copy:/paste: 才能讓檔案級操作真正生效。
    @objc func copy(_ sender: Any?) { onCopySelected?() }
    @objc func paste(_ sender: Any?) { onPasteFiles?() }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) { return !selectedRowIndexes.isEmpty }
        if item.action == #selector(paste(_:)) { return true }
        return super.validateUserInterfaceItem(item)
    }

    /// 工作區一律標準箭頭游標，絕不殘留 I-Beam
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    // MARK: 框選 vs 原生拖出判定

    /// 點擊點是否落在某列的「圖示或實際檔名文字」上（未選中列點此處拖曳走原生拖出）
    private func isPointOnFileContent(_ point: NSPoint, row: Int) -> Bool {
        guard row >= 0,
              let cell = view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView else {
            return false
        }
        let pt = cell.convert(point, from: self)
        let minX = cell.imageView?.frame.minX ?? 4
        var maxX = cell.imageView?.frame.maxX ?? 22
        if let tf = cell.textField {
            let textWidth = ceil(tf.attributedStringValue.size().width) + 6
            maxX = min(tf.frame.maxX, tf.frame.minX + textWidth)
        }
        return pt.x >= minX && pt.x <= maxX
    }

    /// 此次左鍵按下是否交給原生拖出：
    /// 只有「圖示或實際檔名文字」上的按壓才走原生（含已選中列拖出多檔）；
    /// 右側空白 / 大小 / 時間欄一律可框選（修正已選中列陷阱）
    private func shouldUseNativeDrag(at point: NSPoint, hitRow: Int,
                                     hasCmd: Bool, hasShift: Bool) -> Bool {
        if hitRow < 0 { return false }
        if hasCmd || hasShift { return false }
        return isPointOnFileContent(point, row: hitRow)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        if window?.firstResponder !== self {
            window?.makeFirstResponder(self)   // 若正在重命名，先觸發失焦確認
        }

        // 雙擊一律交給原生處理（觸發 doubleAction 開啟檔案）
        if event.clickCount >= 2 {
            super.mouseDown(with: event)
            return
        }

        let startPoint = convert(event.locationInWindow, from: nil)
        let hitRow = row(at: startPoint)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if shouldUseNativeDrag(at: startPoint, hitRow: hitRow,
                               hasCmd: flags.contains(.command),
                               hasShift: flags.contains(.shift)) {
            super.mouseDown(with: event)   // 原生：點選 + 拖出會話
            return
        }

        // 狀態機：pending →（移動 ≥3pt）active 框選；mouseUp 前未動 = 純點選
        marqueeState = .pending
        marqueeStartDoc = startPoint
        marqueeStartWin = event.locationInWindow
        marqueeHitRow = hitRow
        marqueeInitialSelection = selectedRowIndexes
        marqueeInitialFlags = flags
        marqueeAnchorRow = selectedRowIndexes.first
    }

    override func mouseDragged(with event: NSEvent) {
        guard marqueeState != .idle else {
            super.mouseDragged(with: event)
            return
        }
        let current = convert(event.locationInWindow, from: nil)
        if marqueeState == .pending {
            let dist = hypot(current.x - marqueeStartDoc.x, current.y - marqueeStartDoc.y)
            guard dist >= Self.dragThreshold else { return }
            marqueeState = .active
            shelfContainer?.marqueeLayer.isHidden = false
            startScrollTimer()
        }
        updateMarquee(toDocPoint: current)
    }

    override func mouseUp(with event: NSEvent) {
        switch marqueeState {
        case .idle:
            super.mouseUp(with: event)
        case .pending:
            // 未拖動：純點選（Cmd 切換 / Shift 連選 / 空白取消）
            handlePlainClickOnMouseUp(hitRow: marqueeHitRow,
                                      initialSelection: marqueeInitialSelection,
                                      anchorRow: marqueeAnchorRow,
                                      flags: marqueeInitialFlags)
            endMarquee()
        case .active:
            endMarquee()
        }
    }

    private func endMarquee() {
        marqueeState = .idle
        scrollTimer?.invalidate()
        scrollTimer = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shelfContainer?.marqueeLayer.isHidden = true
        shelfContainer?.marqueeLayer.frame = .zero
        CATransaction.commit()
    }

    /// .common 模式計時器：拖曳期間（eventTracking RunLoop）照常觸發平滑滾動
    private func startScrollTimer() {
        scrollTimer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 40.0, repeats: true) { [weak self] _ in
            guard let self, self.marqueeState == .active, let win = self.window else { return }
            let winPoint = win.mouseLocationOutsideOfEventStream
            self.performSmoothEdgeAutoScroll(windowPoint: winPoint)
            let docPoint = self.convert(winPoint, from: nil)
            self.updateMarquee(toDocPoint: docPoint)
        }
        RunLoop.main.add(t, forMode: .common)
        scrollTimer = t
    }

    /// 更新選取框（文檔座標 → 容器座標）與相交選中集合
    private func updateMarquee(toDocPoint rawCurrent: NSPoint) {
        guard let container = shelfContainer else { return }
        let clamped = NSPoint(
            x: min(max(rawCurrent.x, bounds.minX), bounds.maxX),
            y: min(max(rawCurrent.y, bounds.minY), bounds.maxY)
        )
        let docRect = NSRect(
            x: min(marqueeStartDoc.x, clamped.x),
            y: min(marqueeStartDoc.y, clamped.y),
            width: abs(clamped.x - marqueeStartDoc.x),
            height: abs(clamped.y - marqueeStartDoc.y)
        )

        // 純 CALayer 零延遲繪製（掛容器頂層，不被 RowView 遮擋）
        let layerRect = container.convert(docRect, from: self)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.marqueeLayer.frame = layerRect
        CATransaction.commit()

        var hitIndexes = IndexSet()
        if numberOfRows > 0, docRect.width > 0 || docRect.height > 0 {
            // 純垂直/水平拖曳產生零寬或零高矩形：rows(in:) 會回空 →
            // 命中測試用外擴 0.5pt 的矩形（視覺選框不受影響）
            let hitRect = docRect.insetBy(dx: -0.5, dy: -0.5)
            let candidateRange = rows(in: hitRect)
            if candidateRange.location != NSNotFound, candidateRange.length > 0 {
                let upper = min(numberOfRows, NSMaxRange(candidateRange))
                for r in max(0, candidateRange.location)..<upper {
                    if rect(ofRow: r).intersects(hitRect) {
                        hitIndexes.insert(r)
                    }
                }
            }
        }

        let liveMods = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let nextSelection: IndexSet
        if liveMods.contains(.command) {
            nextSelection = marqueeInitialSelection.symmetricDifference(hitIndexes)
        } else if liveMods.contains(.shift) {
            nextSelection = marqueeInitialSelection.union(hitIndexes)
        } else {
            nextSelection = hitIndexes
        }
        if nextSelection != selectedRowIndexes {
            selectRowIndexes(nextSelection, byExtendingSelection: false)
        }
    }

    private func handlePlainClickOnMouseUp(hitRow: Int,
                                           initialSelection: IndexSet,
                                           anchorRow: Int?,
                                           flags: NSEvent.ModifierFlags) {
        let hasCmd = flags.contains(.command)
        let hasShift = flags.contains(.shift)

        guard hitRow >= 0, hitRow < numberOfRows else {
            if !hasCmd && !hasShift { deselectAll(nil) }
            return
        }

        if hasCmd {
            var next = initialSelection
            if next.contains(hitRow) { next.remove(hitRow) } else { next.insert(hitRow) }
            selectRowIndexes(next, byExtendingSelection: false)
        } else if hasShift {
            let start = anchorRow ?? hitRow
            let range = min(start, hitRow)...max(start, hitRow)
            let next = initialSelection.union(IndexSet(integersIn: range))
            selectRowIndexes(next, byExtendingSelection: false)
        } else {
            selectRowIndexes(IndexSet(integer: hitRow), byExtendingSelection: false)
        }
    }

    /// 拖曳至 ScrollView 上下 26pt 邊緣（或拉出視口外）時線性平滑自動滾動
    private func performSmoothEdgeAutoScroll(windowPoint: NSPoint) {
        guard let scrollView = enclosingScrollView else { return }
        let clipView = scrollView.contentView
        let clipPt = clipView.convert(windowPoint, from: nil)
        let visibleH = clipView.bounds.height

        let maxOffsetY = max(0, bounds.height - visibleH)
        guard maxOffsetY > 0 else { return }

        var deltaY: CGFloat = 0
        if clipPt.y < Self.autoScrollZone {
            let depth = min(max(Self.autoScrollZone - clipPt.y, 0), 65)
            deltaY = -ceil((depth / Self.autoScrollZone) * 8.0)
        } else if clipPt.y > visibleH - Self.autoScrollZone {
            let depth = min(max(clipPt.y - (visibleH - Self.autoScrollZone), 0), 65)
            deltaY = ceil((depth / Self.autoScrollZone) * 8.0)
        }
        guard deltaY != 0 else { return }

        let targetY = min(max(clipView.bounds.origin.y + deltaY, 0), maxOffsetY)
        if targetY != clipView.bounds.origin.y {
            clipView.scroll(to: NSPoint(x: clipView.bounds.origin.x, y: targetY))
            scrollView.reflectScrolledClipView(clipView)
        }
    }

    // MARK: 鍵盤事件

    override func keyDown(with event: NSEvent) {
        // 只取核心修飾鍵；Caps Lock / 輸入法不會干擾 Cmd 判斷
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags == .command {
            switch Int(event.keyCode) {
            case kVK_ANSI_C: onCopySelected?(); return
            case kVK_ANSI_V: onPasteFiles?(); return
            case kVK_ANSI_A: selectAll(nil); return
            case kVK_ANSI_O where !selectedRowIndexes.isEmpty: onOpenSelected?(); return
            case kVK_DownArrow where !selectedRowIndexes.isEmpty:
                onOpenSelected?()   // Finder 慣例：⌘↓ 開啟檔案
                return
            default: break
            }
        }

        switch Int(event.keyCode) {
        case kVK_Delete, kVK_ForwardDelete:
            if !selectedRowIndexes.isEmpty {
                onDeleteSelected?()
                return
            }
        case kVK_Return, kVK_ANSI_KeypadEnter:   // Return → Finder 式原地重命名
            if !selectedRowIndexes.isEmpty {
                onRenameSelected?()
                return
            }
        case kVK_Space:                          // Space → Quick Look 預覽
            if QuickLookController.shared.isPreviewVisible {
                QuickLookController.shared.closePreviewIfOpen()
                return
            }
            if !selectedRowIndexes.isEmpty,
               QuickLookController.shared.togglePreview() {
                return
            }
        default:
            break
        }
        super.keyDown(with: event)
    }

    // MARK: QLPreviewPanel 響應鏈掛接

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        QuickLookController.shared.beginControl(of: panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        QuickLookController.shared.endControl(of: panel)
    }
}

// MARK: - 列視圖：懸停淡灰回饋（選中高亮由系統繪製）

private final class ShelfRowView: NSTableRowView {

    private var isHovered = false { didSet { needsDisplay = true } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    /// 視窗隱藏/復用移出時重置懸停，避免高亮殘留
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { isHovered = false }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if isHovered && !isSelected {
            NSColor.labelColor.withAlphaComponent(0.07).setFill()
            dirtyRect.fill()
        }
    }

}

// MARK: - 安全索引

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
