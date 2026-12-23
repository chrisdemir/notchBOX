import AppKit
import Testing
@testable import Nooksi

struct DesignSystemTests {
    @Test func controlHierarchyKeepsEnabledIconsLegible() {
        #expect(NooksiControlTokens.activeSymbolOpacity == 1)
        #expect(NooksiControlTokens.inactiveNavigationOpacity >= 0.80)
        #expect(NooksiControlTokens.disabledSymbolOpacity < NooksiControlTokens.inactiveNavigationOpacity)
        #expect(
            NooksiControlTokens.symbolOpacity(
                for: .secondary,
                isActive: false,
                isEnabled: true
            ) == 1
        )
        #expect(
            NooksiControlTokens.symbolOpacity(
                for: .navigation,
                isActive: false,
                isEnabled: true
            ) == NooksiControlTokens.inactiveNavigationOpacity
        )
        #expect(
            NooksiControlTokens.diameter(for: .primary)
                > NooksiControlTokens.diameter(for: .secondary)
        )
        #expect(
            NooksiControlTokens.diameter(for: .secondary)
                > NooksiControlTokens.diameter(for: .tertiary)
        )
    }

    @Test @MainActor func missingArtworkUsesNeutralFallback() {
        let palette = ArtworkPaletteResolver.shared.palette(
            for: "missing-\(UUID())",
            data: nil
        )
        #expect(palette == .fallback)
    }

    @Test @MainActor func artworkColorsAreConstrainedForLegibleControls() {
        let dark = ArtworkPaletteResolver.constrained(red: 0, green: 0, blue: 0)
        let bright = ArtworkPaletteResolver.constrained(red: 1, green: 1, blue: 1)
        let vivid = ArtworkPaletteResolver.constrained(red: 1, green: 0, blue: 0.8)

        #expect(max(dark.red, dark.green, dark.blue) >= 0.54)
        #expect(max(bright.red, bright.green, bright.blue) <= 0.79)
        #expect(max(vivid.red, vivid.green, vivid.blue) <= 0.79)
        #expect(max(vivid.red, vivid.green, vivid.blue) - min(vivid.red, vivid.green, vivid.blue) < 0.60)
        #expect(abs(bright.red - bright.green) < 0.001)
        #expect(abs(bright.green - bright.blue) < 0.001)
    }

    @Test @MainActor func artworkLegibilityScenariosKeepAConstrainedAdaptivePalette() throws {
        let resolver = ArtworkPaletteResolver()
        let scenarios = [
            try solidPNG(.white),
            try solidPNG(.black),
            try solidPNG(NSColor(deviceWhite: 0.48, alpha: 1)),
            try solidPNG(NSColor(deviceRed: 1, green: 0.04, blue: 0.72, alpha: 1)),
            try detailedTextArtworkPNG()
        ]

        for (index, data) in scenarios.enumerated() {
            let palette = resolver.palette(for: "legibility-\(UUID())-\(index)", data: data)
            let maximum = max(palette.red, palette.green, palette.blue)
            #expect(maximum >= 0.54)
            #expect(maximum <= 0.79)
        }
    }

    @Test @MainActor func paletteCacheIsStableForAnArtworkRevision() throws {
        let resolver = ArtworkPaletteResolver()
        let redData = try solidPNG(.systemRed)
        let blueData = try solidPNG(.systemBlue)
        let revision = "cache-\(UUID())"

        let first = resolver.palette(for: revision, data: redData)
        let cached = resolver.palette(for: revision, data: blueData)
        let secondRevision = resolver.palette(for: revision + "-2", data: blueData)

        #expect(first == cached)
        #expect(first != secondRevision)
    }

    @MainActor
    private func solidPNG(_ color: NSColor) throws -> Data {
        let image = NSImage(size: NSSize(width: 8, height: 8))
        image.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: 8, height: 8).fill()
        image.unlockFocus()
        let tiff = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    @MainActor
    private func detailedTextArtworkPNG() throws -> Data {
        let image = NSImage(size: NSSize(width: 96, height: 96))
        image.lockFocus()
        NSGradient(colors: [.systemPurple, .systemOrange])?.draw(
            in: NSRect(x: 0, y: 0, width: 96, height: 96),
            angle: 35
        )
        ("NOOKSI" as NSString).draw(
            at: NSPoint(x: 8, y: 38),
            withAttributes: [
                .font: NSFont.boldSystemFont(ofSize: 19),
                .foregroundColor: NSColor.white
            ]
        )
        image.unlockFocus()
        let tiff = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }
}
