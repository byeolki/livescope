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
    /// False without a catalog: search, filter and toggle would act on nothing, so only the message shows.
    let showsControls: Bool
    var onFilter: (BrowserLevelFilter) -> Void = { _ in }
    var onToggleUnlabelled: () -> Void = {}
    var onClose: () -> Void = {}
    @ViewBuilder let searchField: SearchField
    @ViewBuilder let results: Results
    @Environment(\.colorScheme) private var scheme

    public init(
        filter: BrowserLevelFilter, showUnlabelled: Bool, isUnlabelledForced: Bool, showsControls: Bool = true,
        onFilter: @escaping (BrowserLevelFilter) -> Void = { _ in }, onToggleUnlabelled: @escaping () -> Void = {},
        onClose: @escaping () -> Void = {}, @ViewBuilder searchField: () -> SearchField, @ViewBuilder results: () -> Results
    ) {
        self.filter = filter
        self.showUnlabelled = showUnlabelled
        self.isUnlabelledForced = isUnlabelledForced
        self.showsControls = showsControls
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
            if showsControls {
                searchField
                ChipPicker(options: BrowserLevelFilter.allCases, selection: filter, title: \.title, onSelect: onFilter)
                ToggleChip(title: "Show unlabelled", isOn: showUnlabelled || isUnlabelledForced, isEnabled: !isUnlabelledForced, action: onToggleUnlabelled)
            }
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
                CatalogThumbnail(image: thumbnail, side: 36, fallbackTint: Tokens.mapPalette[row.level.group % Tokens.mapPalette.count])
                VStack(alignment: .leading, spacing: 2) {
                    // An unchecked label is set in the secondary colour; VoiceOver says so in the hint.
                    Text(row.name).font(Tokens.TypeScale.label).foreground(row.isLabelShown ? Palette.primaryText : Palette.secondaryText)
                        .lineLimit(2)
                    Text(verbatim: "\(row.level.title.uppercased()) · #\(row.feature) · \(row.frequencyText)")
                        .font(Tokens.TypeScale.numeric).foreground(Palette.secondaryText)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .regular)).foreground(Palette.secondaryText)
            }
            .frame(minHeight: Tokens.Control.minimumTapTarget + Tokens.Space.xs)
            .overlay(alignment: .bottom) { HairlineDivider() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(row.level.title), \(row.frequencyText)")
        .accessibilityHint(row.isLabelShown ? "" : "Label not checked")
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
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    @State private var filter = BrowserLevelFilter.all
    @State private var showUnlabelled = false

    public init(
        catalog: FeatureCatalog?, images: CatalogImages?, missingReason: String?, initialQuery: String = "",
        onOpen: @escaping (Int) -> Void, onClose: @escaping () -> Void
    ) {
        _query = State(initialValue: initialQuery)
        self.catalog = catalog
        self.images = images
        self.missingReason = missingReason
        self.onOpen = onOpen
        self.onClose = onClose
    }

    public var body: some View {
        FeatureBrowserLayout(
            filter: filter, showUnlabelled: showUnlabelled, isUnlabelledForced: catalog?.interim ?? false, showsControls: catalog != nil,
            onFilter: { filter = $0 }, onToggleUnlabelled: { showUnlabelled.toggle() }, onClose: onClose
        ) {
            SearchFieldFrame {
                // The system placeholder grey is about 1.7:1 on the field; the prompt uses the secondary text colour.
                TextField("Search labels", text: $query, prompt: Text("Search labels").foregroundStyle(Palette.secondaryText.resolve(scheme)))
                    .autocorrectionDisabled()
            }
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

/// Selectable options as mono small-caps tabs on a hairline; the selected one is the accent with an underline.
struct ChipPicker<Option: Hashable>: View {
    let options: [Option]
    let selection: Option
    let title: KeyPath<Option, String>
    var onSelect: (Option) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // At the largest text sizes the tabs no longer fit the sheet's width: they scroll instead of pushing the
        // whole sheet off screen.
        ViewThatFits(in: .horizontal) {
            tabs
            ScrollView(.horizontal, showsIndicators: false) { tabs }
        }
        .overlay(alignment: .bottom) { HairlineDivider() }
    }

    private var tabs: some View {
        HStack(spacing: Tokens.Space.l) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button { onSelect(option) } label: {
                    Text(option[keyPath: title].uppercased())
                        .font(Tokens.TypeScale.groupHeader)
                        .tracking(Tokens.TypeScale.monoTracking)
                        .lineLimit(1)
                        .fixedSize()
                        .foreground(isSelected ? Palette.accent : Palette.secondaryText)
                        .padding(.bottom, Tokens.Space.xs)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(isSelected ? Palette.accent.resolve(scheme) : .clear).frame(height: Tokens.Rail.selectedBorder)
                        }
                        .frame(minHeight: Tokens.Control.minimumTapTarget, alignment: .bottom)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option[keyPath: title])
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }
}

/// An on/off control drawn from shapes so it rasterises in snapshots: a square check box, the accent when on.
struct ToggleChip: View {
    let title: String
    let isOn: Bool
    var isEnabled = true
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: Tokens.Space.s) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(isOn ? Palette.accent.resolve(scheme) : .clear)
                        .strokeBorder(isOn ? Palette.accent.resolve(scheme) : Palette.secondaryText.resolve(scheme), lineWidth: 1)
                    if isOn {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foreground(Palette.onAccent)
                    }
                }
                .frame(width: 16, height: 16)
                Text(title).font(Tokens.TypeScale.label).foreground(Palette.primaryText)
                Spacer(minLength: 0)
            }
            .frame(minHeight: Tokens.Control.minimumTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.6)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A 0.5 pt divider in the hairline colour.
struct HairlineDivider: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle().fill(Palette.hairline.resolve(scheme)).frame(height: 0.5)
    }
}

/// A visible close control for every non-root screen (01 section 8).
struct CloseButton: View {
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .regular))
                .foreground(Palette.secondaryText)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous).fill(Palette.raised.resolve(scheme)))
                .frame(width: Tokens.Control.minimumTapTarget, height: Tokens.Control.minimumTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}
