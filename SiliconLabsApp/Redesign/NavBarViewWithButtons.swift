//
//  NavBarViewWithButtons.swift
//  BlueGecko
//
//  Created by Hubert Drogosz on 23/06/2022.
//  Copyright © 2022 SiliconLabs. All rights reserved.
//

import SwiftUI
import Introspect

enum NavigationBarTypography {
    static let titleFontSize: CGFloat = 17

    static var titleUIFont: UIFont {
        UIFont.stolzlMedium(size: titleFontSize)
            ?? UIFont.systemFont(ofSize: titleFontSize, weight: .medium)
    }

    static var titleFont: Font {
        Font(titleUIFont)
    }
}

struct NavBarViewWithButtons<Content : View, Buttons : View>: View {
    let title : String
    let innerView: Content
    let trailingInNavBar : Buttons
    let lineColor: Color
    
    init(title : String, lineColor: Color = Color.appPrimaryBrand, @ViewBuilder innerView: () -> Content, @ViewBuilder trailingInNavBar : () -> Buttons ){
        self.title = title
        self.lineColor = lineColor
        self.innerView = innerView()
        self.trailingInNavBar = trailingInNavBar()
    }
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if lineColor != .clear {
                    Rectangle()
                        .fill(lineColor)
                        .frame(height: 1)
                }
                innerView
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Text(title)
                        .font(.custom("Stolzl-Medium", size: 17))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .silHideSharedBackground()

                ToolbarItem(placement: .navigationBarTrailing) {
                    trailingInNavBar
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                }
                .silHideSharedBackground()
            }
        }
        .navigationViewStyle(.stack)
        .accentColor(.white)
        .introspectNavigationController { navigationController in
            let appearance = UINavigationBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor.appNavigationPrimary
            appearance.backgroundEffect = nil
            appearance.titleTextAttributes = [
                .foregroundColor: UIColor.white,
                .font: UIFont.stolzlMedium(size: 17) as Any
            ]
            appearance.shadowColor = .clear
            appearance.shadowImage = UIImage()

            let plainButton = UIBarButtonItemAppearance(style: .plain)
            plainButton.normal.backgroundImage = UIImage()
            appearance.buttonAppearance = plainButton
            appearance.backButtonAppearance = plainButton

            navigationController.navigationBar.standardAppearance = appearance
            navigationController.navigationBar.compactAppearance = appearance
            navigationController.navigationBar.scrollEdgeAppearance = appearance
            if #available(iOS 15.0, *) {
                navigationController.navigationBar.compactScrollEdgeAppearance = appearance
            }
            navigationController.navigationBar.tintColor = .white
            navigationController.navigationBar.isTranslucent = false

            SILNavBarChrome.flatten(on: navigationController.navigationBar)
            SILNavBarChrome.hideSharedBackground(on: navigationController.topViewController?.navigationItem)
        }
    }
}

struct NavBarViewWithButtons_Previews: PreviewProvider {
    static var previews: some View {
        NavBarViewWithButtons(title: "", innerView: {
        }, trailingInNavBar: {HStack {
            Button(action: {
                print("Icon pressed...")
            }) {
                Image(systemName: "person.crop.circle").imageScale(.large)
            }
        
            Button(action: {
                print("Icon pressed...")
            }) {
                Image(systemName: "person.crop.circle").imageScale(.large)
            }
        }})
    }
}
