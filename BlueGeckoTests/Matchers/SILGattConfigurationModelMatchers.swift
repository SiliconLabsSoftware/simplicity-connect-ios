//
//  SILGattConfigurationModelMatchers.swift
//  BlueGeckoTests
//
//  Created by Grzegorz Janosz on 19/04/2021.
//  Copyright © 2021 SiliconLabs. All rights reserved.
//

@testable import BlueGecko
import Foundation
import Quick
import Nimble

public func hasTheSameBluetoothFields<T: SILGattConfigurationCharacteristicEntity> (_ expectedValue: T?) -> Nimble.Predicate<T> {
    return Nimble.Predicate.define("equal <\(stringify(expectedValue))>") { actualExpression, msg in
        let actualValue = try actualExpression.evaluate()
        switch (expectedValue, actualValue) {
        case (nil, _?):
            return Nimble.PredicateResult(status: .fail, message: msg.appendedBeNilHint())
        case (nil, nil), (_, nil):
            return Nimble.PredicateResult(status: .fail, message: msg)
        case (let expected?, let actual?):
            var matches = expected.name == actual.name
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("characteristic name: \(expected.name ?? "")", actual: "characteristic name: \(actual.name ?? "")"))
            }
            matches = matches && expected.cbuuidString == actual.cbuuidString
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("characteristic cbuuidString: \(expected.cbuuidString)", actual: "characteristic cbuuidString: \(actual.cbuuidString)"))
            }
            matches = matches && expected.properties.count == actual.properties.count
            for property in expected.properties {
                matches = matches && actual.properties.contains(property)
            }
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("characteristic properties: \(expected.properties)", actual: "characteristic properties: \(actual.properties)"))
            }
            matches = matches && expected.initialValueType == actual.initialValueType
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("characteristic initial value type: \(expected.initialValueType)", actual: "characteristic initial value type: \(actual.initialValueType)"))
            }
            matches = matches && expected.initialValue == actual.initialValue
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("characteristic initial value: \(expected.initialValue ?? "")", actual: "characteristic initial value: \(actual.initialValue ?? "")"))
            }
            matches = matches && expected.descriptors.count == actual.descriptors.count
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("descriptors number \(expected.descriptors.count)", actual: "descriptors number \(actual.descriptors.count)"))
            }
            return Nimble.PredicateResult(bool: matches, message: msg)
        }
    }
}

public func hasTheSameBluetoothFields<T: SILGattConfigurationDescriptorEntity> (_ expectedValue: T?) -> Nimble.Predicate<T> {
    return Nimble.Predicate.define("equal <\(stringify(expectedValue))>") { actualExpression, msg in
        let actualValue = try actualExpression.evaluate()
        switch (expectedValue, actualValue) {
        case (nil, _?):
            return Nimble.PredicateResult(status: .fail, message: msg.appendedBeNilHint())
        case (nil, nil), (_, nil):
            return Nimble.PredicateResult(status: .fail, message: msg)
        case (let expected?, let actual?):
            var matches = expected.name == actual.name
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("descriptor name: \(expected.name ?? "")", actual: "descriptor name: \(actual.name ?? "")"))
            }
            matches = matches && expected.cbuuidString == actual.cbuuidString
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("descriptor cbuuidString: \(expected.cbuuidString)", actual: "descriptor cbuuidString: \(actual.cbuuidString)"))
            }
            matches = matches && expected.properties.count == actual.properties.count
            for property in expected.properties {
                matches = matches && actual.properties.contains(property)
            }
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("descriptor properties: \(expected.properties)", actual: "descriptor properties: \(actual.properties)"))
            }
            matches = matches && expected.initialValueType == actual.initialValueType
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("descriptor initial value type: \(expected.initialValueType)", actual: "descriptor initial value type: \(actual.initialValueType)"))
            }
            matches = matches && expected.initialValue == actual.initialValue
            if !matches {
                return Nimble.PredicateResult(bool: false, message: ExpectationMessage.expectedCustomValueTo("descriptor initial value: \(expected.initialValue ?? "")", actual: "descriptor initial value: \(actual.initialValue ?? "")"))
            }
            return Nimble.PredicateResult(bool: matches, message: msg)
        }
    }
}
