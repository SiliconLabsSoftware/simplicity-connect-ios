//
//  TestView.swift
//  BlueGecko
//
//  Created by Hubert Drogosz on 23/06/2022.
//  Copyright © 2022 SiliconLabs. All rights reserved.
//

import SwiftUI
import Introspect

struct TestView: View {
    @StateObject private var reliabilityViewModel = GATTReliabilityViewModel()
    @State private var navHolder = NavControllerHolder()

    var body: some View {
        PickerTabView(
            title: "Test",
            pickableViews: [
                IOPView(),
                ReliabilityView(viewModel: reliabilityViewModel)
            ],
            onPickerChanged: { index in
                // Index 1 is Reliability Test. Leaving it ends the Realm session
                // so other modules keep a clean Activity Log lifecycle.
                if index != 1 {
                    if navHolder.navigationController?.topViewController
                        is SILDemoActivityLogViewController {
                        navHolder.navigationController?.popViewController(animated: true)
                    }
                    reliabilityViewModel.endActivityLogSession(reason: "switched_away_from_reliability")
                }
            }
        )
        .introspectNavigationController { navigationController in
            navHolder.navigationController = navigationController
        }
    }
}

struct IOPTestView_Previews: PreviewProvider {
    static var previews: some View {
        TestView()
    }
}
