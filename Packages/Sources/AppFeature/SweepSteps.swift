import CleanKit
import ComposableArchitecture
import DesignSystem
import SwiftUI

/// The items of one method, as listed by the review and the simulation.
private struct MethodList: View {
  let title: String
  let note: String
  let systemImage: String
  let method: CleanMethod
  let items: [SweepFeature.Planned]

  var body: some View {
    if !items.isEmpty {
      HStack(alignment: .top, spacing: Spacing.medium) {
        Image(systemName: systemImage)
          .frame(width: Spacing.xLarge)
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
          HStack {
            Text(title).font(Typography.rowTitle)
            Spacer()
            Text(size(items.total)).font(Typography.size)
          }
          Text(note)
            .font(Typography.rowDetail)
            .fixedSize(horizontal: false, vertical: true)
          ForEach(items) { planned in
            HStack {
              if method == .officialCommand, let command = planned.item.command {
                Text(command.line).monospaced()
              } else {
                Text(planned.item.name)
                  .help(planned.item.url.path(percentEncoded: false))
              }
              Spacer()
              Text(size(planned.item.sizeInBytes)).monospacedDigit()
            }
            .font(Typography.rowDetail)
            .foregroundStyle(Palette.secondaryText)
          }
        }
      }
      .foregroundStyle(method == .deletePermanently ? AnyShapeStyle(.red) : AnyShapeStyle(Palette.primaryText))
    }
  }
}

/// The last look before anything is removed. Permanent deletions come first,
/// and then Return cancels.
struct SweepReviewSheet: View {
  let store: StoreOf<SweepFeature>

  var body: some View {
    let items = store.review ?? []
    let permanent = items.using(.deletePermanently)
    VStack(alignment: .leading, spacing: Spacing.large) {
      VStack(alignment: .leading, spacing: Spacing.xSmall) {
        Text("Clean \(itemCount(items.count))?")
          .font(Typography.headline)
        Text("\(size(items.total)) in total. Check the list before you go on.")
          .foregroundStyle(Palette.secondaryText)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.large) {
          MethodList(
            title: "Deleted permanently", note: "Skips the Trash. This can't be undone.",
            systemImage: "exclamationmark.triangle", method: .deletePermanently, items: permanent
          )
          MethodList(
            title: "Goes to the Trash",
            note: "You can put these back. The space is freed when you empty the Trash.",
            systemImage: "trash", method: .trash, items: items.using(.trash)
          )
          MethodList(
            title: "Official commands to run",
            note: "They don't use the Trash, and may free less than the folder's size.",
            systemImage: "terminal", method: .officialCommand, items: items.using(.officialCommand)
          )
        }
      }
      .frame(maxHeight: 320)
      HStack {
        if !permanent.isEmpty {
          Text("Return cancels.")
            .font(Typography.rowDetail)
            .foregroundStyle(Palette.secondaryText)
        }
        Spacer()
        if permanent.isEmpty {
          Button("Cancel") { store.send(.reviewCancelled) }
            .keyboardShortcut(.cancelAction)
          Button("Clean \(itemCount(items.count))") { store.send(.confirmTapped) }
            .keyboardShortcut(.defaultAction)
        } else {
          Button("Cancel") { store.send(.reviewCancelled) }
            .keyboardShortcut(.defaultAction)
          Button(role: .destructive) {
            store.send(.confirmTapped)
          } label: {
            Text("Clean and Delete Permanently").foregroundStyle(.red)
          }
        }
      }
    }
    .padding(Spacing.xLarge)
    .frame(width: 520)
    .onExitCommand { store.send(.reviewCancelled) }
  }
}

struct SweepSimulationView: View {
  let store: StoreOf<SweepFeature>

  var body: some View {
    let items = store.selected
    let now = store.freeBytes
    let after = now.map { $0 + items.using(.officialCommand).total + items.using(.deletePermanently).total }
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
          HStack(spacing: Spacing.medium) {
            Image(systemName: "eye").font(.title2)
            VStack(alignment: .leading) {
              Text("Simulation").font(Typography.headline)
              Text("Nothing on your Mac was changed. This is what a real cleanup would do.")
                .foregroundStyle(Palette.secondaryText)
            }
            Spacer()
          }
          .padding(Spacing.large)
          .overlay(
            RoundedRectangle(cornerRadius: Spacing.medium)
              .strokeBorder(Palette.secondaryText, style: StrokeStyle(lineWidth: 1, dash: [5]))
          )
          HStack(alignment: .top) {
            figure("Free now", now)
            figure("Free right after", after)
            figure("Free once the Trash is emptied", after.map { $0 + items.using(.trash).total })
          }
          Divider()
          MethodList(
            title: "Would delete permanently", note: "These couldn't be put back.",
            systemImage: "exclamationmark.triangle", method: .deletePermanently,
            items: items.using(.deletePermanently)
          )
          MethodList(
            title: "Would move to the Trash", note: "You could put these back.",
            systemImage: "trash", method: .trash, items: items.using(.trash)
          )
          MethodList(
            title: "Would run official commands",
            note: "Without the Trash. They may free less than the folder's size.",
            systemImage: "terminal", method: .officialCommand, items: items.using(.officialCommand)
          )
        }
        .padding(Spacing.large)
      }
      Divider()
      HStack {
        Spacer()
        Button("Back to List") { store.send(.backToListTapped) }
        Button("Review \(itemCount(items.count))…") { store.send(.reviewTapped) }
          .buttonStyle(.borderedProminent)
          .disabled(items.isEmpty)
      }
      .padding(Spacing.large)
    }
  }

  private func figure(_ title: String, _ bytes: Int64?) -> some View {
    VStack(alignment: .leading, spacing: Spacing.xSmall) {
      Text(title)
        .font(Typography.rowDetail)
        .foregroundStyle(Palette.secondaryText)
      Text(bytes.map(size) ?? "Unknown")
        .font(Typography.headline)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct SweepCleaningView: View {
  let store: StoreOf<SweepFeature>
  let run: SweepFeature.Run

  var body: some View {
    VStack(spacing: Spacing.medium) {
      Text("Cleaning \(min(run.done + 1, run.batch.count)) of \(run.batch.count)")
        .font(Typography.headline)
      if let current = run.current {
        Text("\(current.item.name), \(size(current.item.sizeInBytes))")
        if current.method == .officialCommand, let command = current.item.command {
          Text("Running \(command.line)")
            .font(Typography.rowDetail)
            .foregroundStyle(Palette.secondaryText)
        }
      }
      ProgressView(value: Double(run.done), total: Double(max(run.batch.count, 1)))
        .frame(width: 320)
      Text("\(size(run.freedBytes)) freed · \(size(run.trashedBytes)) in the Trash")
      Button(run.isStopping ? "Stopping…" : "Stop") { store.send(.stopTapped) }
        .disabled(run.isStopping)
      Text("Stopping lets the current item finish first.")
        .font(Typography.rowDetail)
        .foregroundStyle(Palette.secondaryText)
    }
    .padding(Spacing.xLarge)
  }
}

struct SweepResultView: View {
  let store: StoreOf<SweepFeature>
  let run: SweepFeature.Run

  var body: some View {
    ScrollView {
      VStack(spacing: Spacing.large) {
        Text("\(run.cleaned.count) of \(itemCount(run.reports.count + run.notStarted)) cleaned")
          .font(Typography.headline)
        Text(freed)
          .foregroundStyle(Palette.secondaryText)
        if run.notStarted > 0 {
          Text("Stopped. \(itemCount(run.notStarted)) left untouched.")
        }
        ForEach(run.failed) { report in
          HStack(spacing: Spacing.medium) {
            Image(systemName: "exclamationmark.triangle")
              .foregroundStyle(Palette.review)
            VStack(alignment: .leading) {
              Text("\(report.planned.item.name) wasn't cleaned, \(size(report.planned.item.sizeInBytes))")
                .font(Typography.rowTitle)
              Text(report.outcome.refusal?.message ?? "")
                .font(Typography.rowDetail)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Try Again") { store.send(.retryTapped(report.id)) }
          }
          .padding(Spacing.medium)
          .background(Palette.rowBackground, in: RoundedRectangle(cornerRadius: Spacing.small))
        }
        summary(.trash, "moved to the Trash", "trash")
        summary(.officialCommand, "cleaned by official commands", "terminal")
        summary(.deletePermanently, "deleted permanently", "xmark.bin")
        HStack {
          if run.trashedBytes > 0 { Button("Open Trash") { store.send(.openTrashTapped) } }
          Button("Done") { store.send(.doneTapped) }
            .buttonStyle(.borderedProminent)
        }
      }
      .frame(maxWidth: 520)
      .padding(Spacing.xLarge)
      .frame(maxWidth: .infinity)
    }
    .defaultScrollAnchor(.center, for: .alignment)
  }

  private var freed: String {
    let now = "\(size(run.freedBytes)) freed."
    guard run.trashedBytes > 0 else { return now }
    return "\(now) Emptying the Trash frees another \(size(run.trashedBytes))."
  }

  @ViewBuilder
  private func summary(_ method: CleanMethod, _ text: String, _ systemImage: String) -> some View {
    let reports = run.cleaned.filter { $0.planned.method == method }
    if !reports.isEmpty {
      HStack {
        Label("\(itemCount(reports.count)) \(text)", systemImage: systemImage)
        Spacer()
        Text(size(reports.reduce(0) { $0 + $1.outcome.freedBytes + $1.outcome.trashedBytes }))
          .font(Typography.size)
      }
    }
  }
}
