import LiveScopeCore
import LiveScopeUI
import SwiftUI

enum MockScreen: String, CaseIterable {
    case live = "S1-live"
    case inspector = "S2-mock"
}

/// A composed still of the approved direction A "Instrument" (ADR-043): camera image from the offscreen
/// renderer plus SwiftUI chrome, the rail on the page panel below the camera.
struct ComposedStill: View {
    /// File-name prefix of the approved direction's stills.
    static let directionName = "A-instrument"

    let screen: MockScreen
    let size: CGSize
    let insets: DeviceInsets
    let scene: FixtureScene
    let cameraImage: CGImage
    let cameraArea: CGRect
    @Environment(\.colorScheme) private var scheme

    static let railPanelPadding = Tokens.Space.s

    /// The camera area for a layout, in points; the renderer draws exactly this rectangle.
    static func cameraArea(size: CGSize, insets: DeviceInsets) -> CGRect {
        let panel = Tokens.Rail.chipHeight + 2 * railPanelPadding + insets.bottom
        return CGRect(x: 0, y: 0, width: size.width, height: size.height - panel)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Palette.page.resolve(scheme)
            Image(decorative: cameraImage, scale: 2)
                .resizable()
                .frame(width: cameraArea.width, height: cameraArea.height)
                .offset(x: cameraArea.minX, y: cameraArea.minY)
            if screen == .inspector { outline }
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                MockTopBar()
                MockHUD()
            }
            .padding(.horizontal, Tokens.Space.m)
            .padding(.top, insets.top + Tokens.Space.xs)
            railPanel
            if screen == .inspector { sheet }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private var rail: some View {
        HStack(spacing: Tokens.Space.xs) {
            ForEach(scene.railItems()) { item in
                MockRailChip(item: item, isSelected: item.slot == 0)
            }
        }
    }

    private var railPanel: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 0) {
                Rectangle().fill(Palette.hairline.resolve(scheme)).frame(height: 0.5)
                rail.padding(Self.railPanelPadding)
                Spacer().frame(height: insets.bottom)
            }
            .background(Palette.surface.resolve(scheme))
        }
    }

    private var square: CGRect { PatchGrid.aspectFitSquare(in: cameraArea) }

    private var outline: some View {
        PatchOutline(rect: scene.analysis.grid.cellRect(ofPatch: scene.inspectedPatch, in: square))
    }

    private var sheet: some View {
        VStack {
            Spacer()
            MockInspectorSheet(patch: scene.inspectedPatch, side: scene.analysis.grid.side, rows: scene.inspectorRows(patch: scene.inspectedPatch))
                .frame(height: size.height * 0.5)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: Tokens.Radius.sheet, topTrailingRadius: Tokens.Radius.sheet, style: .continuous)
                        .fill(Palette.surface.resolve(scheme))
                        .shadow(color: .black.opacity(0.25), radius: 12, y: -2))
        }
    }
}
