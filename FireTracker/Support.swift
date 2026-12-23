//
//  Support.swift
//  FireTracker
//
//  유료 다운로드 앱이다. 앱을 산 사람은 모든 기능을 추가 결제 없이 쓴다 — 잠기는 기능도 요금제도 없다.
//  앱 안에서 받는 돈은 개발자 응원하기(팁)뿐이고, 팁은 아무것도 열지 않는다.
//

import StoreKit
import LeeoKit

@MainActor
enum Support {
    /// 개발자 응원하기 — 소모성 세 가지, 작은 것부터.
    static let tipJar = LeeoTipJar(config: LeeoTipJarConfig(productIDs: [
        "com.devkoan.FireTracker.tip.small",
        "com.devkoan.FireTracker.tip.medium",
        "com.devkoan.FireTracker.tip.large",
    ]))

    /// 요금제가 있던 때 시작한 자동 갱신 구독이 아직 살아 있는가. 이제 구독이 여는 것은 없으므로
    /// 설정에 해지하러 가는 길을 보인다.
    static func hasOldSubscription() async -> Bool {
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productType == .autoRenewable { return true }
        }
        return false
    }
}
