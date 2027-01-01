import SwiftUI
import WidgetKit

private struct TodayEntry: TimelineEntry {
  let date: Date
}

private struct TodayProvider: TimelineProvider {
  func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: Date()) }

  func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
    completion(TodayEntry(date: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
    // Static launch surface: no workspace, task data, or refresh budget needed.
    completion(Timeline(entries: [TodayEntry(date: Date())], policy: .never))
  }
}

private struct TodayWidgetView: View {
  @Environment(\.colorScheme) private var colorScheme

  private var backdrop: Color {
    colorScheme == .dark
      ? Color(red: 31 / 255.0, green: 30 / 255.0, blue: 29 / 255.0)
      : Color(red: 250 / 255.0, green: 249 / 255.0, blue: 245 / 255.0)
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 5) {
      Image(systemName: "checkmark.circle")
        .font(.title3.weight(.semibold))
        .accessibilityHidden(true)
      Text("widget.today")
        .font(.headline)
        .lineLimit(2)
        .minimumScaleFactor(0.8)
      Text("widget.open")
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(2)
        .minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
    .widgetURL(WidgetOpenTodayURL.location)
  }

  var body: some View {
    if #available(iOS 17.0, *) {
      content.containerBackground(for: .widget) { backdrop }
    } else {
      content.padding(14).background(backdrop)
    }
  }
}

struct ToWorkTodayWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "com.towork.towork.today", provider: TodayProvider()) { _ in
      TodayWidgetView()
    }
    .configurationDisplayName(Text("widget.today"))
    .description(Text("widget.description"))
    .supportedFamilies([.systemSmall])
  }
}

@available(iOS 18.0, *)
struct ToWorkVoiceCaptureControl: ControlWidget {
  static let kind = "com.towork.towork.voice-capture"

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: Self.kind) {
      ControlWidgetButton(action: ControlCenterVoiceCaptureIntent()) {
        Label("control.voiceCapture.title", systemImage: "mic.fill")
      }
    }
    .displayName("control.voiceCapture.title")
    .description("control.voiceCapture.description")
  }
}

@main
struct ToWorkWidgets: WidgetBundle {
  var body: some Widget {
    ToWorkTodayWidget()
    if #available(iOS 18.0, *) {
      ToWorkVoiceCaptureControl()
    }
  }
}
