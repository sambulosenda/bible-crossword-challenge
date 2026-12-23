//
//  ReminderLockScreen.swift
//  Bible Crossword Challenge
//
//  The top of an iPhone's Lock Screen with tomorrow's reminder on it: what the
//  player is being asked to say yes to, at the time they've picked. Onboarding's
//  reminder page only. It replaced a large black bell (2026-12-22), which said
//  "notifications" to someone deciding whether they wanted this one.
//

import SwiftUI

struct ReminderLockScreen: View {
    let minutes: Int
    let day: Date
    let title: String
    let message: String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var timeText: String {
        ReminderTime.date(fromMinutes: minutes).formatted(date: .omitted, time: .shortened)
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            Capsule()
                .fill(.black)
                .frame(width: 78, height: 22)

            VStack(spacing: 0) {
                Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(timeText)
                    .font(.system(size: 54, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: minutes)
            }

            NotificationPreviewCard(title: title, message: message, fill: cardFill)
        }
        // A picture of a screen: the page's own words carry the text size.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, Theme.Spacing.s + 4)
        .padding(.top, Theme.Spacing.s + 4)
        .padding(.bottom, Theme.Spacing.l)
        .background {
            // The phone runs off the bottom, into the page.
            UnevenRoundedRectangle(topLeadingRadius: 44, topTrailingRadius: 44, style: .continuous)
                .fill(screenFill)
                .mask {
                    LinearGradient(
                        stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
        }
        .frame(maxWidth: 340)
    }

    private var screenFill: Color {
        colorScheme == .dark ? Color(.secondarySystemGroupedBackground) : Color(.systemGray5)
    }

    /// Lifted off the screen in dark, where the usual card colour is the
    /// screen's own.
    private var cardFill: Color {
        colorScheme == .dark ? Color(.tertiarySystemGroupedBackground) : Theme.surface
    }
}

/// Morning, afternoon or evening, one tap each. The player's own hour is one
/// of the three and starts selected; an exact time is in Settings.
struct ReminderTimeChoices: View {
    let choices: [Int]
    @Binding var minutes: Int

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        layout {
            ForEach(choices, id: \.self) { choice in
                button(for: choice)
            }
        }
        .sensoryFeedback(.selection, trigger: minutes)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reminder time")
    }

    private func button(for choice: Int) -> some View {
        let isSelected = choice == minutes
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            minutes = choice
        } label: {
            VStack(spacing: 2) {
                Text(ReminderTime.partOfDay(choice))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? Theme.accent : .primary)
                Text(ReminderTime.date(fromMinutes: choice).formatted(date: .omitted, time: .shortened))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, Theme.Spacing.s)
            .padding(.horizontal, Theme.Spacing.xs)
            .background(Theme.surface, in: shape)
            .overlay {
                shape.strokeBorder(isSelected ? Theme.accent : .clear, lineWidth: 2)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    @Previewable @State var minutes = 20 * 60 + 30
    VStack(spacing: 24) {
        ReminderLockScreen(
            minutes: minutes, day: .now, title: "Today's puzzle is ready",
            message: "“The LORD is my shepherd; I shall not want.” — Psalm 23:1"
        )
        ReminderTimeChoices(choices: ReminderTime.choices(around: 20 * 60 + 30), minutes: $minutes)
    }
    .padding()
    .background(Theme.background)
}
