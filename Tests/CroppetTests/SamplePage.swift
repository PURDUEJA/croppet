import SwiftUI

/// An invented page to take a screenshot of.
struct SamplePage: View {
    @MainActor static func picture(_ size: CGSize) -> CGImage? {
        let renderer = ImageRenderer(content: SamplePage().frame(width: size.width, height: size.height))
        renderer.scale = 2
        return renderer.cgImage
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Lemonade stand report").font(.system(size: 30, weight: .bold))
            HStack(spacing: 20) {
                card("Cups sold", "248"); card("Lemons used", "96"); card("Takings", "$372")
            }
            HStack(alignment: .bottom, spacing: 20) {
                ForEach(Array([60, 95, 80, 120, 150, 135, 175].enumerated()), id: \.offset) { _, height in
                    RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.98, green: 0.80, blue: 0.30))
                        .frame(height: CGFloat(height))
                }
            }
        }
        .foregroundStyle(Color(white: 0.15))
        .frame(width: 560)
        .padding(.leading, 200)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color(red: 0.99, green: 0.98, blue: 0.95))
    }

    private func card(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 14)).opacity(0.65)
            Text(value).font(.system(size: 32, weight: .semibold))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// The picture shown when someone shares a link to the website.
struct ShareCard: View {
    let result: CGImage

    @MainActor static func picture(_ result: CGImage) -> CGImage? { ImageRenderer(content: ShareCard(result: result)).cgImage }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(red: 0.961, green: 0.820, blue: 0.361)
            HStack(spacing: 14) {
                Image(nsImage: NSImage(contentsOfFile: "docs/icon.png")!).resizable().frame(width: 58, height: 58)
                Text("Croppet").font(.custom("Figtree-SemiBold", size: 40))
            }
            .offset(x: 56, y: 48)
            Text("Edit and design your screenshots before you send them").font(.custom("Figtree-SemiBold", size: 56)).lineSpacing(-5)
                .frame(width: 370, alignment: .leading).offset(x: 58, y: 140)
            Text("Free for Windows and Mac").font(.custom("Figtree-Medium", size: 28)).offset(x: 60, y: 530)
            Image(decorative: result, scale: 1).resizable().scaledToFit().frame(width: 700)
                .clipShape(RoundedRectangle(cornerRadius: 10)).offset(x: 468, y: 100)
        }
        .foregroundStyle(Color(red: 0.09, green: 0.125, blue: 0.18))
        .frame(width: 1200, height: 630)
    }
}
