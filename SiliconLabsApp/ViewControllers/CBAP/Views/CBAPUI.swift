import SwiftUI
import UIKit

// MARK: - App-wide “Central connected” card look (dark elevated panel + maroon primary action)

enum CBAPStyle {
    //sil_siliconLabsRedColor
    static let corner: CGFloat = 10
    static let maroon = Color(red: 0.46, green: 0.14, blue: 0.15)
    static let startAdvBlue = Color("sil_siliconLabsRedColor")
    static let scanGreen = Color.green
    static let statusIcon = Color.green
    /// Shared body/title text color (matches Certificate / empty-state titles).
    static let title = Color(UIColor.darkGray)
    static let titleSecondary = Color(UIColor.darkGray).opacity(0.7)
}

struct CBAPCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: CBAPStyle.corner, style: .continuous)
                    .fill(cardBackground)
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.12), radius: 8, y: 2)
    }

    private var cardBackground: Color {
        colorScheme == .dark
            ? Color(white: 0.11)
            : Color(UIColor.secondarySystemGroupedBackground)
    }
}

struct CBAPStatusHeader: View {
    let systemImage: String
    let title: String
    var titleColor: Color = CBAPStyle.title
    var iconColor: Color = CBAPStyle.statusIcon
    var trailing: String?

    var body: some View {
        HStack(alignment: .center) {
            Image(systemName: systemImage)
                .foregroundColor(iconColor)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(titleColor)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(CBAPStyle.titleSecondary)
            }
        }
    }
}

struct CBAPMaroonButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(CBAPStyle.startAdvBlue) // Same red as Scan Device / Disconnect
                .foregroundColor(.white)
                .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }
}

struct CBAPSplitActionRow: View {
    /// Left button label (`Start Advertisement` or `Stop Advertising`).
    var leftTitle: String = "Start Advertisement"
    /// `false` while already advertising with no client (Start Adv disabled).
    var canTapLeft: Bool
    /// `false` while phone is peripheral (advertising / client linked) so Scan cannot tear down the link.
    var canTapScan: Bool = true
    var onLeft: () -> Void
    var onScan: () -> Void

    private let buttonCorner: CGFloat = 10

    var body: some View {
        HStack(spacing: 12) {
            // Outlined secondary action (matches empty-state mock)
            Button {
                onLeft()
            } label: {
                Text(leftTitle)
                    .font(.system(size: 13, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .foregroundColor(canTapLeft ? CBAPStyle.startAdvBlue : CBAPStyle.startAdvBlue.opacity(0.4))
                    .background(Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: buttonCorner, style: .continuous)
                            .stroke(canTapLeft ? CBAPStyle.startAdvBlue : CBAPStyle.startAdvBlue.opacity(0.4), lineWidth: 1.5)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canTapLeft)

            // Filled primary action
            Button {
                onScan()
            } label: {
                Text("Scan Device")
                    .font(.system(size: 13, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(canTapScan ? CBAPStyle.startAdvBlue : CBAPStyle.startAdvBlue.opacity(0.4))
                    .foregroundColor(.white.opacity(canTapScan ? 1 : 0.7))
                    .cornerRadius(buttonCorner)
            }
            .buttonStyle(.plain)
            .disabled(!canTapScan)
        }
    }
}

extension View {
    /// App background image used across Si Connect screens (`bgView_image`).
    func cbapScreenBackground() -> some View {
        self.background(
            Image("bgView_image")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()
        )
    }
}
