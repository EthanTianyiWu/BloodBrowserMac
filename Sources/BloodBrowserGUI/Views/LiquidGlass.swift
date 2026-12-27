import SwiftUI

extension View {
    @ViewBuilder
    func macLiquidGlass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: shape)
            } else {
                self.glassEffect(.regular, in: shape)
            }
        } else {
            self.fallbackMacGlass(in: shape)
        }
        #else
        self.fallbackMacGlass(in: shape)
        #endif
    }

    private func fallbackMacGlass<S: InsettableShape>(in shape: S) -> some View {
        self
            .background(.ultraThinMaterial, in: shape)
            .overlay(
                shape.stroke(Color.primary.opacity(0.12), lineWidth: 0.6)
            )
    }
}
