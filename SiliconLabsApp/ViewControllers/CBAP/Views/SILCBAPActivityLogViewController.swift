//
//  SILCBAPActivityLogViewController.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import UIKit

/// CBAP Activity Log with Central / Peripheral segment filter (Range Test TX/RX pattern).
final class SILCBAPActivityLogViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let source: SILDemoActivityLogSource
    private let service = SILDemoActivityLogService.shared
    private let pinnedSessionId: String?

    private var logs: [SILLogDataModel] = []
    private var selectedRole: SILCBAPDemoConfiguration.Role = .central

    private let modeSegmentContainer = UIView()
    private let modeSegment = UISegmentedControl(items: ["Central", "Peripheral"])
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let shareButton = UIButton(type: .system)
    private let autoScrollButton = UIButton(type: .system)
    private let scrollToTopButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)

    private let cellReuseIdentifier = NSStringFromClass(SILBrowserLogTableViewCell.self)
    private var displayedNavigationTitle: String?
    private var shouldAutoScroll = true
    private var isApplyingTableUpdates = false

    init(source: SILDemoActivityLogSource) {
        self.source = source
        if case .currentSession = source {
            pinnedSessionId = SILDemoActivityLogService.shared.currentSessionId
        } else {
            pinnedSessionId = nil
        }
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        self.source = .currentSession
        self.pinnedSessionId = SILDemoActivityLogService.shared.currentSessionId
        super.init(coder: coder)
    }

    private var resolvedSessionId: String? {
        switch source {
        case .currentSession:
            return pinnedSessionId ?? service.currentSessionId
        case .session(let id):
            return id
        }
    }

    private var activePartitionKeys: [String] {
        SILCBAPDemoConfiguration.partitionKeys(for: selectedRole)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.sil_background()
        setupModeSegment()
        setupTableView()
        setupShareButton()
        setupNavigationBar()
        addObserverForReload()
        selectInitialRole()
        reloadLogs()
        updateNavigationTitle()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Drop any red hairline left on the nav bar (same seam as the white line).
        removeNavigationAccentLinesFromNavigationBar()
        view.viewWithTag(99888)?.removeFromSuperview()
        clearNavBarBottomShadow()
        addWhiteLineBelowNavigationBar()
        addRedLineBelowNavigationBar(below: modeSegmentContainer)
        navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setupNavigationBar()
        shouldAutoScroll = true
        updateAutoScrollButtonAppearance()
        reloadLogs()
        updateNavigationTitle()
        tableView.reloadData()
        tableView.layoutIfNeeded()
        scrollToBottomIfNeeded(animated: true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        restoreNavBarBottomShadow()
        navigationController?.tabBarController?.showTabBarAndUpdateFrames()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent, case .currentSession = source {
            service.flushLiveSessionToRealmNow()
        }
    }

    // MARK: - Setup

    private func setupModeSegment() {
        modeSegmentContainer.translatesAutoresizingMaskIntoConstraints = false
        modeSegmentContainer.backgroundColor = UIColor.appNavigationPrimary

        modeSegment.translatesAutoresizingMaskIntoConstraints = false
        modeSegment.selectedSegmentIndex = 0
        modeSegment.addTarget(self, action: #selector(modeSegmentChanged), for: .valueChanged)

        view.addSubview(modeSegmentContainer)
        modeSegmentContainer.addSubview(modeSegment)

        NSLayoutConstraint.activate([
            modeSegmentContainer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            modeSegmentContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            modeSegmentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            modeSegmentContainer.heightAnchor.constraint(equalToConstant: 52),

            modeSegment.leadingAnchor.constraint(equalTo: modeSegmentContainer.leadingAnchor, constant: 16),
            modeSegment.trailingAnchor.constraint(equalTo: modeSegmentContainer.trailingAnchor, constant: -16),
            modeSegment.centerYAnchor.constraint(equalTo: modeSegmentContainer.centerYAnchor)
        ])
    }

    private func setupTableView() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.separatorColor = .clear
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 30.0
        tableView.showsHorizontalScrollIndicator = false
        tableView.showsVerticalScrollIndicator = false
        tableView.register(UINib(nibName: cellReuseIdentifier, bundle: nil), forCellReuseIdentifier: cellReuseIdentifier)
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: modeSegmentContainer.bottomAnchor, constant: 1),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func setupShareButton() {
        let size: CGFloat = 56.0
        shareButton.translatesAutoresizingMaskIntoConstraints = false
        shareButton.backgroundColor = UIColor.sil_siliconLabsRed()
        shareButton.tintColor = UIColor.sil_background()
        shareButton.setImage(UIImage(systemName: "square.and.arrow.up"), for: .normal)
        shareButton.layer.cornerRadius = size / 2
        shareButton.layer.shadowColor = UIColor.black.cgColor
        shareButton.layer.shadowOpacity = 0.2
        shareButton.layer.shadowOffset = CGSize(width: 0, height: 2)
        shareButton.layer.shadowRadius = 3
        shareButton.addTarget(self, action: #selector(shareButtonTapped), for: .touchUpInside)
        view.addSubview(shareButton)

        NSLayoutConstraint.activate([
            shareButton.widthAnchor.constraint(equalToConstant: size),
            shareButton.heightAnchor.constraint(equalToConstant: size),
            shareButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            shareButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16)
        ])
    }

    private func setupNavigationBar() {
        displayedNavigationTitle = "Activity Log"
        configureActivityLogNavIconButton(scrollToTopButton,
                                          image: scrollToTopImage(),
                                          title: "Scroll to Top",
                                          action: #selector(scrollToTopButtonTapped))
        configureActivityLogNavIconButton(autoScrollButton,
                                          image: autoScrollImage(),
                                          title: "Auto Scroll",
                                          action: #selector(autoScrollButtonTapped))
        configureActivityLogNavIconButton(deleteButton,
                                          image: UIImage(named: "delete_trash"),
                                          title: "Clear",
                                          action: #selector(clearButtonTapped))
        installActivityLogNavigationBar(title: "Activity Log",
                                        scrollToTopButton: scrollToTopButton,
                                        autoScrollButton: autoScrollButton,
                                        deleteButton: deleteButton)
    }

    /// Hide global red nav shadow so only the white line shows under the bar.
    private func clearNavBarBottomShadow() {
        guard let navBar = navigationController?.navigationBar else { return }
        let appearance = navBar.standardAppearance.copy()
        appearance.shadowColor = .clear
        appearance.shadowImage = UIImage()
        navBar.standardAppearance = appearance
        navBar.compactAppearance = appearance
        navBar.scrollEdgeAppearance = appearance
    }

    private func restoreNavBarBottomShadow() {
        guard let navBar = navigationController?.navigationBar else { return }
        let appearance = navBar.standardAppearance.copy()
        appearance.shadowColor = UIColor.appPrimaryBrand
        appearance.shadowImage = nil
        navBar.standardAppearance = appearance
        navBar.compactAppearance = appearance
        navBar.scrollEdgeAppearance = appearance
    }

    private func addObserverForReload() {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reloadLogTableView),
                                               name: SILDemoActivityLogService.reloadNotification,
                                               object: nil)
    }

    // MARK: - Actions

    @objc private func modeSegmentChanged() {
        selectedRole = modeSegment.selectedSegmentIndex == 0 ? .central : .peripheral
        reloadLogs()
        tableView.reloadData()
        scrollToBottomIfNeeded(animated: false)
    }

    private func selectInitialRole() {
        let centralKey = SILCBAPDemoConfiguration.Partition.central
        let peripheralKey = SILCBAPDemoConfiguration.Partition.peripheral
        let hasCentral: Bool
        let hasPeripheral: Bool
        switch source {
        case .currentSession:
            hasCentral = !service.currentSessionEntries(fallbackSessionId: pinnedSessionId, partitionKeys: [centralKey]).isEmpty
            hasPeripheral = !service.currentSessionEntries(fallbackSessionId: pinnedSessionId, partitionKeys: [peripheralKey]).isEmpty
        case .session(let id):
            hasCentral = !service.entries(forSession: id, partitionKeys: [centralKey]).isEmpty
            hasPeripheral = !service.entries(forSession: id, partitionKeys: [peripheralKey]).isEmpty
        }
        if hasCentral || !hasPeripheral {
            selectedRole = .central
            modeSegment.selectedSegmentIndex = 0
        } else {
            selectedRole = .peripheral
            modeSegment.selectedSegmentIndex = 1
        }
    }

    @objc private func clearButtonTapped() {
        switch source {
        case .currentSession:
            let alert = UIAlertController(title: "Clear Activity Log",
                                          message: "Clear all log entries for this session? Logging will continue while you stay in the demo.",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
            alert.addAction(UIAlertAction(title: "Clear", style: .destructive, handler: { [weak self] _ in
                self?.clearCurrentSessionEntries()
            }))
            present(alert, animated: true, completion: nil)

        case .session(let sessionId):
            let sessionName = service.displayName(forSession: sessionId)
            let alert = UIAlertController(title: "Delete Activity Log",
                                          message: "Are you sure you want to delete \"\(sessionName)\"? This cannot be undone.",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
            alert.addAction(UIAlertAction(title: "Delete", style: .destructive, handler: { [weak self] _ in
                self?.deleteSessionAndGoBack(sessionId: sessionId)
            }))
            present(alert, animated: true, completion: nil)
        }
    }

    private func clearCurrentSessionEntries() {
        service.clearCurrentSessionEntries(fallbackSessionId: pinnedSessionId)
        logs = []
        tableView.reloadData()
        updateNavigationTitle()
    }

    private func deleteSessionAndGoBack(sessionId: String) {
        service.deleteSession(sessionId: sessionId)
        navigationController?.popViewController(animated: true)
    }

    @objc private func autoScrollButtonTapped() {
        shouldAutoScroll.toggle()
        updateAutoScrollButtonAppearance()
        scrollToBottomIfNeeded()
    }

    @objc private func scrollToTopButtonTapped() {
        shouldAutoScroll = false
        updateAutoScrollButtonAppearance()
        scrollToTop(animated: true)
    }

    @objc private func shareButtonTapped() {
        if case .currentSession = source {
            service.flushLiveSessionToRealmNow()
        }
        guard let sessionId = resolvedSessionId else { return }
        let roleLabel = selectedRole == .central ? "Central" : "Peripheral"
        let logsString = "CBAP Activity Log (\(roleLabel)):\n"
            + service.logsString(forSession: sessionId, partitionKeys: activePartitionKeys)
        let sharingActivity = UIActivityViewController(activityItems: [logsString], applicationActivities: nil)
        if let popOver = sharingActivity.popoverPresentationController {
            popOver.sourceView = shareButton
            popOver.sourceRect = CGRect(x: shareButton.bounds.midX, y: shareButton.bounds.midY, width: 0, height: -16)
            popOver.permittedArrowDirections = .down
        }
        present(sharingActivity, animated: true, completion: nil)
    }

    // MARK: - Data

    private func reloadLogs() {
        switch source {
        case .currentSession:
            logs = service.currentSessionEntries(fallbackSessionId: pinnedSessionId, partitionKeys: activePartitionKeys)
        case .session(let id):
            logs = service.entries(forSession: id, partitionKeys: activePartitionKeys)
        }
    }

    @objc private func reloadLogTableView() {
        applyTableUpdates()
    }

    private func applyTableUpdates() {
        isApplyingTableUpdates = true
        updateNavigationTitle()

        switch source {
        case .currentSession:
            logs = service.currentSessionEntries(fallbackSessionId: pinnedSessionId, partitionKeys: activePartitionKeys)
            tableView.reloadData()
            tableView.layoutIfNeeded()
            scrollToBottomIfNeeded(animated: false)
            DispatchQueue.main.async { [weak self] in
                self?.isApplyingTableUpdates = false
            }

        case .session(let id):
            defer { isApplyingTableUpdates = false }
            let newEntries = service.entries(forSession: id, partitionKeys: activePartitionKeys)
            guard newEntries.count > logs.count else {
                logs = newEntries
                tableView.reloadData()
                return
            }
            let appended = Array(newEntries[logs.count...])
            logs.append(contentsOf: appended)
            let indexPaths = (logs.count - appended.count..<logs.count).map { IndexPath(row: $0, section: 0) }
            tableView.performBatchUpdates({
                self.tableView.insertRows(at: indexPaths, with: .none)
            }, completion: { [weak self] _ in
                self?.scrollToBottomIfNeeded(animated: true)
            })
        }
    }

    private func updateNavigationTitle() {
        let newTitle: String
        switch source {
        case .currentSession:
            newTitle = service.currentSessionDisplayName(fallbackSessionId: pinnedSessionId)
        case .session(let id):
            newTitle = service.displayName(forSession: id)
        }
        guard newTitle != displayedNavigationTitle else { return }
        displayedNavigationTitle = newTitle
        updateActivityLogNavigationTitle(newTitle)
    }

    private func scrollToBottomIfNeeded(animated: Bool = true) {
        guard shouldAutoScroll, !logs.isEmpty else { return }
        tableView.layoutIfNeeded()

        let lastIndexPath = IndexPath(row: logs.count - 1, section: 0)
        if lastIndexPath.row < tableView.numberOfRows(inSection: 0) {
            tableView.scrollToRow(at: lastIndexPath, at: .bottom, animated: animated)
            return
        }

        scrollToBottomUsingContentOffset(animated: animated)
    }

    private func scrollToBottomUsingContentOffset(animated: Bool) {
        tableView.layoutIfNeeded()

        let contentHeight = tableView.contentSize.height
        let visibleHeight = tableView.bounds.height
        guard contentHeight > 0, visibleHeight > 0 else { return }

        let bottomInset = tableView.adjustedContentInset.bottom
        let topInset = tableView.adjustedContentInset.top
        let maxOffsetY = max(-topInset, contentHeight - visibleHeight + bottomInset)
        tableView.setContentOffset(CGPoint(x: 0, y: maxOffsetY), animated: animated)
    }

    private func scrollToTop(animated: Bool = true) {
        guard !logs.isEmpty else { return }
        tableView.layoutIfNeeded()

        let firstIndexPath = IndexPath(row: 0, section: 0)
        if tableView.numberOfRows(inSection: 0) > 0 {
            tableView.scrollToRow(at: firstIndexPath, at: .top, animated: animated)
            return
        }

        let topInset = tableView.adjustedContentInset.top
        tableView.setContentOffset(CGPoint(x: 0, y: -topInset), animated: animated)
    }

    private func autoScrollImage() -> UIImage? {
        let symbol = shouldAutoScroll ? "arrow.down.circle.fill" : "arrow.down.circle"
        return UIImage(systemName: symbol)
    }

    private func scrollToTopImage() -> UIImage? {
        UIImage(systemName: "arrow.up.circle")
    }

    private func updateAutoScrollButtonAppearance() {
        autoScrollButton.setImage(autoScrollImage()?.withRenderingMode(.alwaysTemplate), for: .normal)
        autoScrollButton.tintColor = .white
    }

    // MARK: - UITableViewDataSource

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        logs.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: cellReuseIdentifier, for: indexPath)
        if let logCell = cell as? SILBrowserLogTableViewCell {
            logCell.setValues(logs[indexPath.row])
        }
        cell.backgroundColor = indexPath.row % 2 == 0 ? UIColor.sil_background() : UIColor.sil_bgWhite()
        return cell
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard !isApplyingTableUpdates else { return }
        shouldAutoScroll = false
        updateAutoScrollButtonAppearance()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard !isApplyingTableUpdates else { return }
        if !decelerate {
            updateAutoScrollFromScrollPosition()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard !isApplyingTableUpdates else { return }
        updateAutoScrollFromScrollPosition()
    }

    private func updateAutoScrollFromScrollPosition() {
        shouldAutoScroll = isLastRowVisible()
        updateAutoScrollButtonAppearance()
    }

    private func isLastRowVisible() -> Bool {
        guard let lastVisible = tableView.indexPathsForVisibleRows?.last else { return false }
        return lastVisible.row + 1 == logs.count
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}
