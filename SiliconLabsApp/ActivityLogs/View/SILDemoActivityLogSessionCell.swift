//
//  SILDemoActivityLogSessionCell.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//
//  Card-style UITableViewCell for one row in Recent Activity Logs. Layout and
//  outlets live in ActivityLog.storyboard; this class applies Stolzl fonts,
//  left-aligned title/detail rows, and the edit-button rename callback.
//
//  Configure via configure(with:dateFormatter:). Shadow and corner radius are
//  applied by SILTableViewWithShadowCells in the history view controller (one
//  section per cell). Subclasses SILCell for shadow reuse handling.
//

import UIKit

final class SILDemoActivityLogSessionCell: SILCell {
    static let reuseIdentifier = "SILDemoActivityLogSessionCell"

    @IBOutlet private weak var titleLabel: UILabel!
    @IBOutlet private weak var editButton: UIButton!
    @IBOutlet private weak var demoNameLabel: UILabel!
    @IBOutlet private weak var eventsLabel: UILabel!
    @IBOutlet private weak var dateLabel: UILabel!

    var onEditTapped: (() -> Void)?

    private var mediumFont: UIFont = .systemFont(ofSize: 16, weight: .medium)
    private var regularFont: UIFont = .systemFont(ofSize: 16)

    override func awakeFromNib() {
        super.awakeFromNib()
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .white
        configureAppearance()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        onEditTapped = nil
    }

    private func configureAppearance() {
        let middleSize = UIFont.getMiddleFontSize()
        mediumFont = UIFont.stolzlMedium(size: middleSize) ?? UIFont.systemFont(ofSize: middleSize, weight: .medium)
        regularFont = UIFont.stolzlRegular(size: middleSize) ?? UIFont.systemFont(ofSize: middleSize)

        titleLabel.font = mediumFont
        titleLabel.textColor = UIColor.sil_primaryText()
        titleLabel.textAlignment = .left

        editButton.setImage(UIImage(named: "EditDisabled"), for: .normal)
        editButton.tintColor = UIColor.sil_siliconLabsRed()

        for label in [demoNameLabel, eventsLabel, dateLabel] {
            label?.textAlignment = .left
            label?.numberOfLines = 0
        }
    }

    func configure(with summary: SILDemoActivityLogSessionSummary, dateFormatter: DateFormatter) {
        titleLabel.text = summary.displayName
        demoNameLabel.attributedText = detailText(label: "Demo Name", value: summary.demoNameDetail)
        eventsLabel.attributedText = detailText(label: "Total Events", value: "\(summary.eventCount)")
        dateLabel.attributedText = detailText(label: "Date", value: dateFormatter.string(from: summary.date))
    }

    private func detailText(label: String, value: String) -> NSAttributedString {
        let result = NSMutableAttributedString(
            string: "\(label): ",
            attributes: [
                .font: mediumFont,
                .foregroundColor: UIColor.sil_primaryText()
            ]
        )
        result.append(NSAttributedString(
            string: value,
            attributes: [
                .font: regularFont,
                .foregroundColor: UIColor.sil_primaryText()
            ]
        ))
        return result
    }

    @IBAction private func editButtonTapped(_ sender: UIButton) {
        onEditTapped?()
    }
}
