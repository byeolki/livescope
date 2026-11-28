import CoreGraphics
import LiveScopeCore
import SwiftUI

/// S3 layout (01 section 7): title row with Close, search, level filter, "Show unlabelled", then results.
/// The search field and results are passed in, so the app uses a `TextField` and a lazy scroll list while
/// snapshots use rasterisable stand-ins (ADR-031).
public struct FeatureBrowserLayout<SearchField: View, Results: View>: View {
    let filter: BrowserLevelFilter
    let showUnlabelled: Bool
    let isUnlabelledForced: Bool
    var onFilter: (BrowserLevelFilter) -> Void = { _ in }
    var onToggleUnlabelled: () -> Void = {}
    var onClose: () -> Void = {}
    @ViewBuilder let searchField: SearchField
    @ViewBuilder let results: Results
    @Environment(\.colorScheme) private var scheme

    public init(
        filter: BrowserLevelFilter, showUnlabelled: Bool, isUnlabelledForced: Bool,
        onFilter: @escaping (BrowserLevelFilter) -> Void = { _ in }, onToggleUnlabelled: @escaping () -> Void = {},
        onClose: @escaping () -> Void = {}, @ViewBuilder searchField: () -> SearchField, @ViewBuilder results: () -> Results
    ) {
        self.filter = filter
        self.showUnlabelled = showUnlabelled
        self.isUnlabelledForced = isUnlabelledForced
        self.onFilter = onFilter
        self.onToggleUnlabelled = onToggleUnlabelled
        self.onClose = onClose
        self.searchField = searchField()
        self.results = results()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            HStack {
                Text("Features").font(Tokens.TypeScale.title).foreground(Palette.primaryText)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                CloseButton(action: onClose)
            }
            searchField
            ChipPicker(options: BrowserLevelFilter.allCases, selection: filter, title: \.title, onSelect: onFilter)
            ToggleChip(title: "Show unlabelled", isOn: showUnlabelled || isUnlabelledForced, isEnabled: !isUnlabelledForced, action: onToggleUnlabelled)
            results
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, Tokens.Space.m)
        .padding(.top, Tokens.Space.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.surface.resolve(scheme))
    }
}

/// One S3 row: crop, label, level and how often it fires.
public struct BrowserRowView: View {
    let row: BrowserRow
    let thumbnail: CGImage?
    var onOpen: () -> Void = {}

    public init(row: BrowserRow, thumbnail: CGImage?, onOpen: @escaping () -> Void = {}) {
        self.row = row
        self.thumbnail = thumbnail
        self.onOpen = onOpen
    }

    public var body: some View {
        Button(action: onOpen) {
            HStack(spacing: Tokens.Space.s) {
                CatalogThumbnail(image: thumbnail, side: 40, fallbackTint: Tokens.mapPalette[row.level.group % Tokens.mapPalette.count])
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Tokens.Space.xxs + 2) {
                        ConfidenceDot(isLabelShown: row.isLabelShown)
                        Text(row.name).font(Tokens.TypeScale.label).foreground(Palette.primaryText).lineLimit(1)
                    }
                    Text("\(row.level.title) · \(row.frequencyText)").font(Tokens.TypeScale.caption).foreground(Palette.secondaryText)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foreground(Palette.secondaryText)
            }
            .frame(minHeight: Tokens.Control.minimumTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(row.level.title), \(row.frequencyText)")
    }
}

/// S3 `noResults` and `catalogMissing`: a message with at most one action.
public struct BrowserMessage: View {
    let title: String
    let detail: String?
    var action: (title: String, run: () -> Void)?

    public init(title: String, detail: String? = nil, action: (title: String, run: () -> Void)? = nil) {
        self.title = title
        self.detail = detail
        self.action = action
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
            Text(title).font(Tokens.TypeScale.headline).foreground(Palette.primaryText)
            if let detail {
                Text(detail).font(Tokens.TypeScale.label).foreground(Palette.error).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if let action {
                Button(action.title, action: action.run)
                    .font(Tokens.TypeScale.headline)
                    .foreground(Palette.accent)
                    .frame(minHeight: Tokens.Control.minimumTapTarget)
                    .buttonStyle(.plain)
            }
        }
        .padding(.top, Tokens.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The search field's frame; the app puts a `TextField` inside, snapshots a `Text`.
public struct SearchFieldFrame<Field: View>: View {
    @ViewBuilder let field: Field
    @Environment(\.colorScheme) private var scheme

    public init(@ViewBuilder field: () -> Field) {
        self.field = field()
    }

    public var body: some View {
        HStack(spacing: Tokens.Space.xs) {
            Image(systemName: "magnifyingglass").foreground(Palette.secondaryText).accessibilityHidden(true)
            field.font(Tokens.TypeScale.body)
        }
        .padding(.horizontal, Tokens.Space.s)
        .frame(minHeight: Tokens.Control.minimumTapTarget)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous).fill(Palette.raised.resolve(scheme)))
    }
}

/// Live S3: owns the query, filter and toggle; results scroll lazily (1,000+ rows).
public struct FeatureBrowserView: View {
    let catalog: FeatureCatalog?
    let images: CatalogImages?
    let missingReason: String?
    var onOpen: (Int) -> Void
    var onClose: () -> Void
    @State private var query = ""
    @State private var filter = BrowserLevelFilter.all
    @State private var showUnlabelled = false

    public init(catalog: FeatureCatalog?, images: CatalogImages?, missingReason: String?, onOpen: @escaping (Int) -> Void, onClose: @escaping () -> Void) {
        self.catalog = catalog
        self.images = images
        self.missingReason = missingReason
        self.onOpen = onOpen
        self.onClose = onClose
    }

    public var body: some View {
        FeatureBrowserLayout(
            filter: filter, showUnlabelled: showUnlabelled, isUnlabelledForced: catalog?.interim ?? false,
            onFilter: { filter = $0 }, onToggleUnlabelled: { showUnlabelled.toggle() }, onClose: onClose
        ) {
            SearchFieldFrame { TextField("Search labels", text: $query).autocorrectionDisabled() }
        } results: {
            results
        }
    }

    @ViewBuilder
    private var results: some View {
        if let catalog {
            let rows = FeatureBrowser.rows(catalog: catalog, query: query, filter: filter, showUnlabelled: showUnlabelled)
            if rows.isEmpty {
                BrowserMessage(title: FeatureBrowser.noResultsMessage(query: query), action: (title: "Clear search", run: { query = "" }))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in
                            BrowserRowView(row: row, thumbnail: images?.thumbnail(feature: row.feature)) { onOpen(row.feature) }
                        }
                    }
                }
            }
        } else {
            BrowserMessage(title: "The model could not be loaded", detail: missingReason)
        }
    }
}

/// A row of selectable capsules (level filter), styled like the level control but on a surface.
struct ChipPicker<Option: Hashable>: View {
    let options: [Option]
    let selection: Option
    let title: KeyPath<Option, String>
    var onSelect: (Option) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button { onSelect(option) } label: {
                    Text(option[keyPath: title])
                        .font(Tokens.TypeScale.label)
                        .lineLimit(1)
                        .fixedSize()
                        .foreground(isSelected ? Palette.primaryText : Palette.secondaryText)
                        .padding(.horizontal, Tokens.Space.s)
                        .frame(minHeight: Tokens.Control.capsuleHeight - 6)
                        .background(Capsule().fill(isSelected ? Palette.surface.resolve(scheme) : .clear))
                        .overlay(Capsule().strokeBorder(isSelected ? Palette.hairline.resolve(scheme) : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Palette.raised.resolve(scheme)))
    }
}

/// An on/off control drawn from shapes so it rasterises in snapshots; selection is an outline plus tint.
struct ToggleChip: View {
    let title: String
    let isOn: Bool
    var isEnabled = true
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: Tokens.Space.xxs + 2) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .foreground(isOn ? Palette.accent : Palette.secondaryText)
                Text(title).font(Tokens.TypeScale.label).foreground(Palette.primaryText)
            }
            .padding(.horizontal, Tokens.Space.s)
            .frame(minHeight: Tokens.Control.capsuleHeight)
            .background(Capsule().fill(isOn ? Palette.accent.resolve(scheme).opacity(0.12) : Palette.raised.resolve(scheme)))
            .overlay(Capsule().strokeBorder(isOn ? Palette.accent.resolve(scheme) : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A visible close control for every non-root screen (01 section 8).
struct CloseButton: View {
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .semibold))
                .foreground(Palette.secondaryText)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Palette.raised.resolve(scheme)))
                .frame(width: Tokens.Control.minimumTapTarget, height: Tokens.Control.minimumTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}
