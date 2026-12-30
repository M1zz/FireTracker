//
//  FireTrackerWidget.swift
//  FireTrackerWidget
//
//  홈 화면에 퇴사각(예상 퇴사 시점)과 달성률을 띄운다.
//  앱이 App Group 에 적어 둔 FireSummary 만 읽는다 — 금액은 없다.
//

import WidgetKit
import SwiftUI

private let accent = Color(red: 232 / 255, green: 163 / 255, blue: 61 / 255)

/// 앱의 `ProLink.widget` 과 같은 주소.
private enum ProWidgetLink {
    static let url = URL(string: "firetracker://pro/widget")!
}

struct FireEntry: TimelineEntry {
    let date: Date
    let summary: FireSummary?
}

struct FireProvider: TimelineProvider {
    func placeholder(in context: Context) -> FireEntry {
        FireEntry(date: Date(), summary: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (FireEntry) -> Void) {
        completion(FireEntry(date: Date(), summary: context.isPreview ? .preview : FireSummary.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FireEntry>) -> Void) {
        // 앱이 숫자를 바꿀 때마다 직접 다시 그리게 한다. 그 사이엔 하루 한 번이면 충분.
        let entry = FireEntry(date: Date(), summary: FireSummary.load())
        let next = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct FireWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FireEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    @ViewBuilder
    private var content: some View {
        if entry.summary?.widgetLocked == true, entry.summary?.locked != true {
            proPlaceholder
        } else if let s = entry.summary, s.goalConfigured, !s.locked {
            switch family {
            case .accessoryRectangular: rectangular(s)
            case .accessoryCircular: circular(s)
            default: small(s)
            }
        } else {
            placeholderView(locked: entry.summary?.locked == true)
        }
    }

    /// 이름표. 앱 이름이 한 줄에 들어가지 않는 언어에서는 줄이거나 자르지 않고 그림만 둔다.
    private func nameTag(_ icon: String) -> some View {
        ViewThatFits(in: .horizontal) {
            Label("퇴사각", systemImage: icon).lineLimit(1)
            Image(systemName: icon)
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(accent)
    }

    /// 퇴사일이 주인공이다. 글자를 줄이지 않고, 긴 날짜는 한 단계씩 작은 글꼴(본문까지)로 바꿔 한 줄에 넣는다.
    private func small(_ s: FireSummary) -> some View {
        let date = s.fireDateText ?? String(localized: "아직 멀어요")
        return VStack(alignment: .leading, spacing: 6) {
            nameTag("flame.fill")
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                ForEach([Font.TextStyle.title2, .title3, .body], id: \.self) { style in
                    Text(date)
                        .font(.system(style, design: .rounded, weight: .bold))
                        .lineLimit(1)
                }
                Text(date)
                    .font(.system(.body, design: .rounded, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ProgressView(value: min(s.progress, 1))
                .tint(accent)
            Text("목표의 \(percent(s.progress))")
                .font(.body)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .dynamicTypeSize(.large)
    }

    private func rectangular(_ s: FireSummary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(s.fireDateText ?? String(localized: "아직 멀어요"), systemImage: "flame.fill")
                .font(.headline)
                .lineLimit(1)
            Text("목표의 \(percent(s.progress))")
                .font(.body)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(.large)
    }

    private func circular(_ s: FireSummary) -> some View {
        Gauge(value: min(s.progress, 1)) {
            Image(systemName: "flame.fill")
        } currentValueLabel: {
            Text(percent(s.progress))
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }

    private func placeholderView(locked: Bool) -> some View {
        let message = Text(locked ? "앱 잠금 중이라 숫자를 가렸어요" : "앱에서 목표를 정하면 여기에 퇴사일이 떠요")
            .font(.body)
            .foregroundStyle(.secondary)
        // 긴 언어에서 안내가 다 들어가지 않으면 이름표를 빼고 안내만 둔다
        return ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 6) {
                nameTag(locked ? "lock.fill" : "flame.fill")
                message.fixedSize(horizontal: false, vertical: true)
            }
            message
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dynamicTypeSize(.large)
    }

    /// 위젯은 퇴사각 Pro 에서 열린다. 누르면 앱이 그 페이월을 연다.
    @ViewBuilder
    private var proPlaceholder: some View {
        switch family {
        case .accessoryCircular:
            Image(systemName: "lock.fill")
                .widgetURL(ProWidgetLink.url)
        case .accessoryRectangular:
            Label("Pro로 열기", systemImage: "lock.fill")
                .font(.headline)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            .dynamicTypeSize(.large)
            .widgetURL(ProWidgetLink.url)
        default:
            VStack(alignment: .leading, spacing: 6) {
                nameTag("lock.fill")
                Spacer(minLength: 0)
                Text("Pro로 열기")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .dynamicTypeSize(.large)
            .widgetURL(ProWidgetLink.url)
        }
    }

    private func percent(_ v: Double) -> String {
        (min(v, 1)).formatted(.percent.precision(.fractionLength(0)))
    }
}

struct FireTrackerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FireTrackerWidget", provider: FireProvider()) { entry in
            FireWidgetView(entry: entry)
        }
        .configurationDisplayName("퇴사각")
        .description("지금 속도면 언제 그만둘 수 있는지 보여 줘요.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

@main
struct FireTrackerWidgetBundle: WidgetBundle {
    var body: some Widget {
        FireTrackerWidget()
    }
}

private extension FireSummary {
    static let preview = FireSummary(
        fireDate: Calendar.current.date(byAdding: .year, value: 12, to: Date()),
        ageAtFire: 48, progress: 0.32, goalConfigured: true, locked: false, updatedAt: Date())
}
