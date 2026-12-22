//
//  SILDemoActivityLogHistoryViewController.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//
//  "Recent Activity Logs" history screen. Lists completed demo sessions as
//  card-style rows (one section per session). Opened from the Demo grid LOGS(N)
//  button via ActivityLog.storyboard (`instantiate()`).
//
//  Each row shows session title, demo name, event count, and date. Tapping a row
//  pushes SILDemoActivityLogViewController(source: .session(id:)). The edit
//  button renames a session; the trash nav item clears all history via alert.
//
//  Shows an empty-state message when no completed sessions exist. Observes
//  SILDemoActivityLogService count/reload notifications to stay in sync.
//

import UIKit

class SILDemoActivityLogHistoryViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private enum SortOption {
        case name
        case dateTime
    }

    @IBOutlet private weak var tableView: UITableView!
    @IBOutlet private weak var emptyStateView: UIView!

    private let service = SILDemoActivityLogService.shared
    private var sessions: [SILDemoActivityLogSessionSummary] = []
    private var sortOption: SortOption = .dateTime
    private var sortBarButton: UIBarButtonItem!
    private var deleteBarButton: UIBarButtonItem!

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "ddMMMM yyyy h:mma"
        return formatter
    }()

    static func instantiate() -> SILDemoActivityLogHistoryViewController {
        let storyboard = UIStoryboard(name: "ActivityLog", bundle: nil)
        return storyboard.instantiateViewController(withIdentifier: "SILDemoActivityLogHistoryViewController") as! SILDemoActivityLogHistoryViewController
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configureTableView()
        setupNavigationBar()
        addObservers()
        // Remove logs older than 10 days before showing the list.
        service.purgeExpiredSessions()
        reloadSessions()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addRedLineBelowNavigationBar()
        navigationController?.navigationBar.tintColor = .white
        navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
        service.purgeExpiredSessions()
        reloadSessions()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.tabBarController?.showTabBarAndUpdateFrames()
    }

    // MARK: - Setup

    private func configureTableView() {
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 120.0
        tableView.separatorStyle = .none
        tableView.backgroundColor = .clear
        tableView.tableFooterView = UIView()
        if #available(iOS 15.0, *) {
            tableView.sectionHeaderTopPadding = 0
        }
    }

    private func setupNavigationBar() {
        // Two trailing icons only — use a smaller reserve so the full title fits.
        setLeftAlignedTitle("Recent Activity Logs",
                            reservedTrailing: UIViewController.recentActivityHistoryTrailingReserve)
        navigationController?.navigationBar.tintColor = .white

        let sortImage = (UIImage(named: "sortIcon") ?? UIImage(systemName: "arrow.up.arrow.down"))?
            .withRenderingMode(.alwaysTemplate)
        sortBarButton = UIBarButtonItem(image: sortImage,
                                        style: .plain,
                                        target: self,
                                        action: #selector(sortButtonTapped))
        sortBarButton.tintColor = .white
        sortBarButton.accessibilityLabel = "Sort"

        let deleteImage = (UIImage(named: "delete_trash") ?? UIImage(systemName: "trash"))?
            .withRenderingMode(.alwaysTemplate)
        deleteBarButton = UIBarButtonItem(image: deleteImage,
                                          style: .plain,
                                          target: self,
                                          action: #selector(clearAllTapped))
        deleteBarButton.tintColor = .white
        deleteBarButton.accessibilityLabel = "Clear all activity log history"

        SILNavBarChrome.hideSharedBackground(on: sortBarButton)
        SILNavBarChrome.hideSharedBackground(on: deleteBarButton)
        navigationItem.rightBarButtonItems = [deleteBarButton, sortBarButton]
        SILNavBarChrome.hideSharedBackground(on: navigationItem)
    }

    private func addObservers() {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reloadFromNotification),
                                               name: SILDemoActivityLogService.countChangedNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reloadFromNotification),
                                               name: SILDemoActivityLogService.reloadNotification,
                                               object: nil)
    }

    // MARK: - Actions

    @objc private func clearAllTapped() {
        let alert = UIAlertController(title: "Clear all activity log history",
                                      message: "This will permanently delete all saved activity logs. This cannot be undone.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "OK", style: .destructive, handler: { [weak self] _ in
            self?.service.clearAllHistory()
        }))
        present(alert, animated: true, completion: nil)
    }

    @objc private func sortButtonTapped() {
        let alert = UIAlertController(title: "Sort", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: sortOption == .name ? "✓ Sort by name" : "Sort by name",
                                      style: .default,
                                      handler: { [weak self] _ in
            self?.setSortOption(.name)
        }))
        alert.addAction(UIAlertAction(title: sortOption == .dateTime ? "✓ Sort by date and time" : "Sort by date and time",
                                      style: .default,
                                      handler: { [weak self] _ in
            self?.setSortOption(.dateTime)
        }))
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        present(alert, animated: true, completion: nil)
    }

    private func setSortOption(_ option: SortOption) {
        sortOption = option
        applySort()
        tableView.reloadData()
    }

    // MARK: - Data

    private func reloadSessions() {
        sessions = service.completedSessions()
        applySort()
        tableView.reloadData()
        updateEmptyState()
    }

    private func updateEmptyState() {
        let isEmpty = sessions.isEmpty
        emptyStateView.isHidden = !isEmpty
        sortBarButton.isEnabled = !isEmpty
        deleteBarButton.isEnabled = !isEmpty
    }

    private func applySort() {
        switch sortOption {
        case .name:
            sessions.sort {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        case .dateTime:
            sessions.sort { $0.date > $1.date }
        }
    }

    @objc private func reloadFromNotification() {
        DispatchQueue.main.async { [weak self] in
            self?.reloadSessions()
        }
    }

    // MARK: - UITableViewDataSource

    func numberOfSections(in tableView: UITableView) -> Int {
        return sessions.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: SILDemoActivityLogSessionCell.reuseIdentifier, for: indexPath)
        if let sessionCell = cell as? SILDemoActivityLogSessionCell {
            let summary = sessions[indexPath.section]
            sessionCell.configure(with: summary, dateFormatter: dateFormatter)
            sessionCell.onEditTapped = { [weak self] in
                self?.presentRenameAlert(sessionId: summary.id, currentName: summary.displayName)
            }
        }
        return cell
    }

    // MARK: - UITableViewDelegate

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        SILTableViewWithShadowCells.tableView(tableView, willDisplay: cell, forRowAt: indexPath)
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        return SILTableViewWithShadowCells.tableView(tableView, viewForHeaderInSection: section, withHeight: 8.0)
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return 8.0
    }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        guard section == sessions.count - 1 else { return nil }
        return SILTableViewWithShadowCells.tableView(tableView, viewForFooterInSection: section, withHeight: LastFooterHeight)
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        return section == sessions.count - 1 ? LastFooterHeight : 0
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let summary = sessions[indexPath.section]
        let detail: UIViewController
        if summary.demoName == SILRangeTestDemoConfiguration.demoName {
            detail = SILRangeTestActivityLogViewController(source: .session(id: summary.id))
        } else if summary.demoName == SILCBAPDemoConfiguration.demoName {
            detail = SILCBAPActivityLogViewController(source: .session(id: summary.id))
        } else if summary.demoName == SILESLDemoConfiguration.demoName {
            detail = SILESLActivityLogViewController(source: .session(id: summary.id))
        } else {
            detail = SILDemoActivityLogViewController(source: .session(id: summary.id))
        }
        navigationController?.pushViewController(detail, animated: true)
    }

    private func presentRenameAlert(sessionId: String, currentName: String) {
        let alert = UIAlertController(title: "Rename Log", message: nil, preferredStyle: .alert)
        alert.addTextField { textField in
            textField.text = currentName
            textField.clearButtonMode = .whileEditing
            textField.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "Save", style: .default, handler: { [weak self] _ in
            guard let name = alert.textFields?.first?.text else { return }
            self?.service.renameSession(sessionId: sessionId, title: name)
        }))
        present(alert, animated: true, completion: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}
