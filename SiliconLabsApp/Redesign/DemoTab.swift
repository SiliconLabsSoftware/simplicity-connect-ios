//
//  DemoTab.swift
//  BlueGecko
//
//  Created by Hubert Drogosz on 04/10/2022.
//  Copyright © 2022 SiliconLabs. All rights reserved.
//

import SwiftUI
import Introspect

/// Observes the completed-session count so the LOGS(N) badge updates live.
final class DemoActivityLogStore: ObservableObject {
    @Published var count: Int

    private var observer: NSObjectProtocol?

    init() {
        count = SILDemoActivityLogService.shared.completedSessionCount()
        observer = NotificationCenter.default.addObserver(forName: SILDemoActivityLogService.countChangedNotification,
                                                          object: nil,
                                                          queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    func refresh() {
        count = SILDemoActivityLogService.shared.completedSessionCount()
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

/// Holds a weak reference to the SwiftUI NavigationView's UINavigationController so
/// the LOGS button can push the UIKit history screen (which keeps its native nav-bar controls).
final class NavControllerHolder {
    weak var navigationController: UINavigationController?
}

struct DemoTab: View {
    @StateObject private var logStore = DemoActivityLogStore()
    @State private var navHolder = NavControllerHolder()

    var body: some View {
        NavBarViewWithButtons(title: "Demo") {
            DemoView()
                .introspectNavigationController { navigationController in
                    navHolder.navigationController = navigationController
                }
        } trailingInNavBar: {
            Button {
                let historyViewController = SILDemoActivityLogHistoryViewController.instantiate()
                navHolder.navigationController?.pushViewController(historyViewController, animated: true)
            } label: {
                Text("LOGS (\(logStore.count))")
                    .font(NavigationBarTypography.titleFont)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .id(logStore.count)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
        }
        .onAppear {
            // Scan→connect sessions may still be live until the Scan tab is left;
            // close them when Demo becomes visible so LOGS(N) includes that visit.
            if SILBrowserActivityLogHelper.shared.isSessionActive {
                SILBrowserActivityLogHelper.shared.endSession(reason: "Returned to Demo tab")
            }
            logStore.refresh()
        }
    }
}

struct DemoTab_Previews: PreviewProvider {
    static var previews: some View {
        DemoTab()
    }
}
