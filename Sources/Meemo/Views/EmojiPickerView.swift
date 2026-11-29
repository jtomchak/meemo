import SwiftUI
import MeemoCore

struct PickerActions: Sendable {
    let close: @MainActor @Sendable () -> Void
    let insert: @MainActor @Sendable (String) -> Void
}

struct EmojiPickerView: View {
    static let size = NSSize(width: 448, height: 470)

    let store: EmojiStore
    let actions: PickerActions

    var body: some View {
        VStack(spacing: 0) {
            SearchHeaderView(store: store)
            Separator()
            if store.query.isEmpty {
                BrowseView(store: store, actions: actions)
            } else {
                ResultsView(store: store, actions: actions)
            }
            Separator()
            FooterView(store: store)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.primary.opacity(0.10), lineWidth: 1)
        }
    }
}

private struct Separator: View {
    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.08))
            .frame(height: 1)
    }
}

// MARK: - Search header

private struct SearchHeaderView: View {
    @Bindable var store: EmojiStore

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.tertiary)
            TextField("Search emoji", text: $store.query)
                .textFieldStyle(.plain)
                .font(.system(size: 17))
                .allowsHitTesting(false)  // keystrokes arrive via the event tap
            if !store.query.isEmpty {
                Button {
                    store.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Browse (empty query)

private struct BrowseView: View {
    let store: EmojiStore
    let actions: PickerActions

    var body: some View {
        HStack(spacing: 0) {
            CategoryRail(store: store)
                .frame(width: 96)
            Rectangle()
                .fill(.primary.opacity(0.08))
                .frame(width: 1)
            EmojiGridView(store: store, actions: actions)
                .frame(maxWidth: .infinity)
        }
    }
}

private struct CategoryRail: View {
    let store: EmojiStore

    private struct Item: Hashable {
        let index: Int
        let icon: String
        let label: String
    }

    private var items: [Item] {
        var all = [Item(index: 0, icon: "clock", label: "Recents")]
        for (i, group) in store.dataset.groups.enumerated() {
            all.append(Item(index: i + 1, icon: groupIcon(group), label: group))
        }
        return all
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(items, id: \.index) { item in
                    CategoryButton(store: store, item: item)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.hidden)
        .background(.primary.opacity(0.02))
    }

    private struct CategoryButton: View {
        let store: EmojiStore
        let item: Item

        var body: some View {
            Button {
                store.categoryIndex = item.index
            } label: {
                VStack(spacing: 5) {
                    Image(systemName: item.icon)
                        .font(.system(size: 16, weight: .medium))
                    Text(item.label)
                        .font(.system(size: 9, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(store.categoryIndex == item.index ? .primary : .secondary)
            .background {
                if store.categoryIndex == item.index {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(.quaternary.opacity(0.6))
                }
            }
            .help(item.label)
        }
    }
}

// MARK: - Results

private struct ResultsView: View {
    let store: EmojiStore
    let actions: PickerActions

    var body: some View {
        EmojiGridView(store: store, actions: actions)
    }
}

// MARK: - Grid

private struct EmojiGridView: View {
    let store: EmojiStore
    let actions: PickerActions

    private let columns = Array(repeating: GridItem(.fixed(41), spacing: 0), count: PanelController.columns)

    var body: some View {
        let results = store.currentResults
        Group {
            if results.isEmpty {
                emptyState(kind: store.query.isEmpty ? .emptyCategory : .noResults)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { offset, record in
                            EmojiCell(record: record, isSelected: offset == store.selectedOffset)
                                .onHover { hovering in
                                    if hovering { store.selectedOffset = offset }
                                }
                                .onTapGesture { actions.insert(record.c) }
                                .contextMenu {
                                    EmojiContextMenu.menu(for: record, actions: actions)
                                }
                        }
                    }
                    .padding(10)
                }
            }
        }
    }

    private enum EmptyKind {
        case emptyCategory
        case noResults
    }

    @ViewBuilder
    private func emptyState(kind: EmptyKind) -> some View {
        VStack(spacing: 8) {
            switch kind {
            case .emptyCategory:
                Image(systemName: "clock")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text("No recent emoji yet")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Text("Anything you insert shows up here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            case .noResults:
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text("No emoji found")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct EmojiCell: View {
    let record: EmojiRecord
    let isSelected: Bool

    var body: some View {
        ZStack {
            if isSelected {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.accentColor.opacity(0.30))
            }
            Text(record.c)
                .font(.system(size: 27))
        }
        .frame(width: 41, height: 41)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if let tones = record.t, !tones.isEmpty {
                Circle()
                    .fill(.primary.opacity(0.25))
                    .frame(width: 4.5, height: 4.5)
                    .offset(x: -4, y: -4)
            }
        }
    }
}

enum EmojiContextMenu {
    @ViewBuilder
    static func menu(for record: EmojiRecord, actions: PickerActions) -> some View {
        if let tones = record.t, !tones.isEmpty {
            Section {
                Button(record.c) { actions.insert(record.c) }
                ForEach(Array(tones.enumerated()), id: \.element) { _, tone in
                    Button(tone) { actions.insert(tone) }
                }
            }
        } else {
            Button(record.c) { actions.insert(record.c) }
        }
        Button("Copy “\(record.n)”") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(record.c, forType: .string)
        }
    }
}

// MARK: - Footer

private struct FooterView: View {
    let store: EmojiStore

    var body: some View {
        let results = store.currentResults
        HStack(spacing: 8) {
            if store.selectedOffset >= 0, store.selectedOffset < results.count {
                let record = results[store.selectedOffset]
                Text(record.c)
                    .font(.system(size: 16))
                VStack(alignment: .leading, spacing: 0) {
                    Text(record.n)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Text(":\(record.s)")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            } else {
                Text("Meemo")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Text("\(results.count)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

func groupIcon(_ name: String) -> String {
    let n = name.lowercased()
    if n.contains("smileys") { return "face.smiling" }
    if n.contains("people") { return "person.2" }
    if n.contains("animal") { return "pawprint" }
    if n.contains("food") { return "fork.knife" }
    if n.contains("travel") { return "airplane" }
    if n.contains("activit") { return "figure.run" }
    if n.contains("object") { return "lightbulb" }
    if n.contains("symbol") { return "star" }
    if n.contains("flag") { return "flag" }
    return "circle.grid.2x2"
}
