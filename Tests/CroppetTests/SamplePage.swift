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
        .padding(.horizontal, 200)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
