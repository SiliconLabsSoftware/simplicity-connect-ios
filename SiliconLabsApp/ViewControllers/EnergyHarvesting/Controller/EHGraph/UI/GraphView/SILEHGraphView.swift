//
//  SILEHGraphView.swift
//  BlueGecko
//
//  Created by Mantosh Kumar on 02/10/25.
//  Copyright © 2025 SiliconLabs. All rights reserved.
//

import UIKit
import Charts
import RxSwift
import RxRelay

class SILEHGraphView: UIView {
    
    private var referenceDate = Date()
    
    var refresh: PublishRelay<Void> = PublishRelay()
    var input: PublishRelay<[SILEHGraphDiscoveredPeripheralData]> = PublishRelay()

    private var disposeBag = DisposeBag()
    
    @IBOutlet weak var contentView: UIView!
    @IBOutlet weak var chartView: EHGraphLineChartView! // renamed from RSSIGraphLineChartView
    
    private let rightArrowButton = SILBigButton()
    private let leftArrowButton = SILBigButton()

    private var minimumYValue: Double = EHRSSIConstants.startYAxisMinimum
    private var maximumYValue: Double = EHRSSIConstants.startYAxisMaximum
    private var followsLiveData = true
    private var isProgrammaticScroll = false
    
    deinit {
        debugPrint("SILGraphView deinit")
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }
    
    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        commonInit()
    }
    
    private func commonInit() {
        Bundle.main.loadNibNamed("SILEHGraphView", owner: self, options: nil)
        addSubview(contentView)
        contentView.backgroundColor = .clear
        contentView.frame = bounds
        contentView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        
        setupInput()
        setupLeftArrowButton()
        setupRightArrowButton()
        chartView.delegate = self
    }
    // GRAPH DATA //
    private func setupInput() {
        input.asObservable()
            .flatMap { Observable.from($0) }
            .subscribe(onNext: { [weak self] cellData in
                guard let self = self else { return }
                if let dataSet = self.chartView.lineData?.dataSets.first(where: { $0.label == cellData.uuid }) as? LineChartDataSet {
                    dataSet.setColor(cellData.color)
                    dataSet.lineWidth = cellData.isSelected ? EHRSSIConstants.selectedLineWidth : EHRSSIConstants.unselectedLineWidth
                    if cellData.isSelected {
                        self.chartView.lineData?.removeDataSet(dataSet)
                        self.chartView.lineData?.append(dataSet)
                    }
                }
            })
            .disposed(by: disposeBag)
        
        input.asObservable().observe(on: ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .flatMap { Observable.from($0) }
            .filter { [weak self] (dataSet) in
                guard let self = self else { return false }
                return self.chartView.checkIfDataSetExist(withLabel: dataSet.uuid)
            }
            .flatMap { data -> Observable<(String, SILRSSIMeasurement, UIColor)> in
                return Observable.from(data.peripheral.rssiMeasurementTable.rssiMeasurements.value).map { (data.peripheral.identityKey, $0, data.color) }.concat(Observable.combineLatest(
                    Observable.just(data.peripheral.identityKey),
                    data.peripheral.rssiMeasurementTable.lastMeasurement.asObservable(),
                    Observable.just(data.color)
                ))
            }
            .map { (id: $0, measurement: $1, color: $2) }
            .subscribe(onNext: { [weak self] val in
                guard let self = self else { return }
                let (id, measurement, color) = val
                self.addOrUpdateDataForPeripheral(id, measurement: measurement, withColor: color)
            })
            .disposed(by: disposeBag)
        //
        refresh.asObservable()
            .debounce(.milliseconds(100), scheduler: MainScheduler.instance)
            .subscribe(onNext: { [weak self] _ in
                self?.refreshGraph()
            })
            .disposed(by: disposeBag)
    }
    
    func startChart() {
        DispatchQueue.main.async {
            self.chartView.resetChart()
        }
    }
    
    func redrawChart() {
        self.chartView.resetChart()
        self.disposeBag = DisposeBag()
        self.setupInput()
    }
    
    func setStartTime(time : Date) {
        self.referenceDate = time
    }
    
    func refreshGraph() {
        let now = Double(Date().timeIntervalSince(referenceDate))
        
        chartView.xAxis.axisMinimum = EHRSSIConstants.startXAxisMinimum
        chartView.xAxis.axisMaximum = max(now, EHRSSIConstants.maxNumberOfVisibleXValues)
        
        chartView.leftAxis.axisMinimum = minimumYValue
        chartView.leftAxis.axisMaximum = maximumYValue
        chartView.setVisibleXRangeMinimum(EHRSSIConstants.minNumberOfVisibleXValues)
        chartView.setVisibleXRangeMaximum(EHRSSIConstants.maxNumberOfVisibleXValues)
        chartView.setVisibleYRangeMinimum(EHRSSIConstants.minNumberOfVisibleYValues, axis: .left)
        chartView.setVisibleYRangeMaximum(EHRSSIConstants.maxNumberOfVisibleYValues, axis: .left)

        chartView.updateXAxisGridLines()
        chartView.lineData?.notifyDataChanged()
        chartView.notifyDataSetChanged()

        if followsLiveData {
            scrollToLiveEdge()
        } else {
            chartView.updateViewPosition()
        }

        updateScrollButtonVisibility()
    }

    private func updateScrollButtonVisibility() {
        let axisMaximum = chartView.xAxis.axisMaximum
        rightArrowButton.isHidden = !(chartView.highestVisibleX + EHRSSIConstants.approximationError  < axisMaximum)
        leftArrowButton.isHidden = chartView.lowestVisibleX == chartView.xAxis.axisMinimum
    }

    private func scrollToLiveEdge() {
        let axisMaximum = chartView.xAxis.axisMaximum
        let xLeft = max(EHRSSIConstants.startXAxisMinimum, axisMaximum - chartView.visibleXRange)

        let top = chartView.valueForTouchPoint(point: CGPoint(x: chartView.viewPortHandler.contentLeft,
                                                              y: chartView.viewPortHandler.contentTop),
                                               axis: .left).y
        let bottom = chartView.valueForTouchPoint(point: CGPoint(x: chartView.viewPortHandler.contentLeft,
                                                                 y: chartView.viewPortHandler.contentBottom),
                                                  axis: .left).y
        let yCenter = (top + bottom) / 2.0
        isProgrammaticScroll = true
        chartView.moveViewTo(xValue: xLeft, yValue: yCenter, axis: .left)
        isProgrammaticScroll = false
    }

    func scrollToLatestData() {
        followsLiveData = true
        refreshGraph()
    }
    
    private func setupRightArrowButton() {
        addSubview(rightArrowButton)
        let arrowSystemImage = UIImage(systemName: "chevron.right")?.withRenderingMode(.alwaysTemplate)
        rightArrowButton.isHidden = true
        rightArrowButton.setImage(arrowSystemImage, for: .normal)
        rightArrowButton.tintColor = .black
        rightArrowButton.translatesAutoresizingMaskIntoConstraints = false
        rightArrowButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12).isActive = true
        rightArrowButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -5).isActive = true
        
        rightArrowButton.extendLeft = EHRSSIConstants.extendedButtonOffset
    
        rightArrowButton.addTarget(self, action: #selector(backToCurrentPosition), for: .touchUpInside)
    }
    
    private func setupLeftArrowButton() {
        addSubview(leftArrowButton)
        let arrowSystemImage = UIImage(systemName: "chevron.left")?.withRenderingMode(.alwaysTemplate)
        leftArrowButton.isHidden = true
        leftArrowButton.setImage(arrowSystemImage, for: .normal)
        leftArrowButton.tintColor = .black
        leftArrowButton.translatesAutoresizingMaskIntoConstraints = false
        leftArrowButton.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 56).isActive = true
        leftArrowButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -5).isActive = true
        
        leftArrowButton.extendRight = EHRSSIConstants.extendedButtonOffset

        leftArrowButton.addTarget(self, action: #selector(backToOriginPosition), for: .touchUpInside)
    }
    
    @objc private func backToCurrentPosition() {
        followsLiveData = true
        scrollToLatestData()
    }
    
    @objc private func backToOriginPosition() {
        followsLiveData = false
        chartView.moveViewToX(0.0)
    }
    
    func resetGraphCompletely() {
        referenceDate = Date()
        minimumYValue = EHRSSIConstants.startYAxisMinimum
        maximumYValue = EHRSSIConstants.startYAxisMaximum
        followsLiveData = true
        chartView.data?.clearValues()
        chartView.data = nil
        chartView.resetChart()
        chartView.notifyDataSetChanged()
    }
    
    func addOrUpdateDataForPeripheral(_ identifier: String, measurement: SILRSSIMeasurement, withColor color: UIColor) {
        
        let yValue = measurement.rssi.doubleValue
        let entry = ChartDataEntry(x: measurement.date.timeIntervalSince(referenceDate), y: yValue )
        
        self.maximumYValue = yValue > maximumYValue ? yValue : maximumYValue
        self.minimumYValue = yValue < minimumYValue ? yValue : minimumYValue
        if let dataSet = chartView.lineData?.dataSets.first(where: { $0.label == identifier }) as? LineChartDataSet {
            
            //print(" dataSet ==== \(dataSet)")
            
            dataSet.append(entry)
        } else {
            chartView.addDataSetFor([entry], identifier: identifier, color: color)
        }
    }
}

struct EHRSSIConstants {
    static let axisBlack = UIColor.lightGray
    
    static let graphLineDisabled = UIColor.lightGray
    
    static func lineColor() -> UIColor {
        return UIColor.appPrimaryBrand
    }
    
    static let minNumberOfVisibleXValues: Double = xAxisGranularity
    static let maxNumberOfVisibleXValues: Double = 30
    static let maxNumberOfVisibleXValuesInt: Int = Int(maxNumberOfVisibleXValues)
    
    static let minNumberOfVisibleYValues: Double = 500
    static let maxNumberOfVisibleYValues: Double = 5000

    static let unselectedLineWidth = 2.0
    static let selectedLineWidth = 3.0
    static let circleRadious = 2.1
    
    static let startYAxisMinimum = 0.0
    static let startYAxisMaximum = 5000.0
    static let yAxisGranularity = 500.0
    
    static let startXAxisMinimum = 0.0
    static let startXAxisMaximum = 30.0
    static let xAxisGranularity = 5.0
    static let xAxisGranularityInt = Int(yAxisGranularity)
    
    static let approximationError: Double = 2.0
    static let extendedButtonOffset: Double = 15
}

extension SILEHGraphView {
    func addRandomVoltagePoint(identifier: String = "Voltage", color: UIColor = UIColor.appPrimaryBrand, voltageValue: Double) {
        DispatchQueue.main.async { [weak self] in guard let self = self else { return }
            
            if self.chartView.data == nil {
                self.chartView.resetChart()
            }
            let x = Date().timeIntervalSince(self.referenceDate)
//            let y = Double.random(in: 2000...3000)  // voltage range (mV)
            let y = voltageValue
            let entry = ChartDataEntry(x: x, y: y)
            if let ds = self.chartView.lineData?.dataSets.first(where: { $0.label == identifier }) as? LineChartDataSet { ds.append(entry)
            } else { self.chartView.addDataSetFor([entry], identifier: identifier, color: color) }
            self.maximumYValue = max(self.maximumYValue, y)
            self.minimumYValue = min(self.minimumYValue, y)
            self.refreshGraph()
        }
    }
}

extension SILEHGraphView: ChartViewDelegate {
    func chartTranslated(_ chartView: ChartViewBase, dX: CGFloat, dY: CGFloat) {
        guard !isProgrammaticScroll, abs(dX) > 2 else { return }
        followsLiveData = false
        updateScrollButtonVisibility()
    }
}
