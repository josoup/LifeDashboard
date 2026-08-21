import SwiftUI

// MARK: - IKB monochrome
// Colour and type come from the taste-app design.
// Structure, spacing, motion and touch targets follow Apple HIG.

enum Ink {
    static let ikb     = Color(hex: 0x002FA7)   // the field
    static let recess  = Color(hex: 0x001E73)   // things that step back
    static let active  = Color(hex: 0x1C4CD6)   // machine-authored
    static let plate   = Color(hex: 0xFFFFFF)   // the block everything sits in
    static let mat     = Color(hex: 0xF4F2EC)   // quieter white
    static let canvas  = Color(hex: 0xE4DAC6)   // warm, for the body

    // No greys anywhere — white at fixed opacities instead.
    static let w100 = Color.white
    static let w75  = Color.white.opacity(0.75)
    static let w60  = Color.white.opacity(0.60)
    static let w45  = Color.white.opacity(0.45)
    static let rule = Color.white.opacity(0.22)
}

enum Metric {
    static let base: CGFloat = 8          // Apple 8pt grid
    static let margin: CGFloat = 22       // taste-app screen margin
    static let gutter: CGFloat = 8        // the blue between blocks
    static let tap: CGFloat = 44          // HIG minimum
    static let rSmall: CGFloat = 8
    static let rButton: CGFloat = 12
    static let rCard: CGFloat = 16
    static let hourHeight: CGFloat = 56
}

enum Motion {
    static let standard = Animation.timingCurve(0.25, 0.1, 0.25, 1, duration: 0.3)
    static let spring   = Animation.timingCurve(0.4, 0, 0.2, 1.4, duration: 0.35)
}

// MARK: - Type
// Archivo Black for display, IBM Plex Mono for everything else.
// Add both to the target and to Info.plist ▸ UIAppFonts / ATSApplicationFontsPath.

extension Font {
    static func display(_ size: CGFloat) -> Font {
        .custom("ArchivoBlack-Regular", size: size, relativeTo: .largeTitle)
    }
    static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .custom("IBMPlexMono-Medium", size: size, relativeTo: .body).weight(weight)
    }
}

struct DisplayText: View {
    let text: String
    var size: CGFloat = 26
    var body: some View {
        Text(text.uppercased())
            .font(.display(size))
            .lineSpacing(-size * 0.1)          // .9 leading
            .tracking(-size * 0.01)
    }
}

struct MonoLabel: View {
    let text: String
    var size: CGFloat = 9
    var opacity: Double = 0.6
    var body: some View {
        Text(text.uppercased())
            .font(.mono(size, weight: .semibold))
            .tracking(size * 0.14)
            .opacity(opacity)
    }
}

// MARK: - Materials
// A monochrome palette can't carry eight hues, so category is carried by the
// *material* a block is made of, with a mono label confirming it. That's closer
// to the design's own logic than inventing colours it doesn't have.

enum BlockMaterial {
    case plate, mat, canvas, active, recess, outline, deadline

    static func forKind(_ kind: String) -> BlockMaterial {
        switch kind {
        case "class":    return .plate
        case "practice": return .canvas
        case "study":    return .active     // authored by the system, so it reads differently
        case "meeting":  return .mat
        case "project":  return .mat
        case "deadline": return .deadline
        case "break":    return .recess
        default:         return .outline
        }
    }

    var background: Color {
        switch self {
        case .plate, .deadline: return Ink.plate
        case .mat:      return Ink.mat
        case .canvas:   return Ink.canvas
        case .active:   return Ink.active
        case .recess:   return Ink.recess
        case .outline:  return .clear
        }
    }

    var foreground: Color {
        switch self {
        case .active:  return Ink.plate
        case .recess:  return Ink.w60
        case .outline: return Ink.w75
        default:       return Ink.ikb
        }
    }

    var stroke: Color { self == .outline ? Ink.rule : .clear }
    var accentBar: Color { self == .deadline ? Ink.active : .clear }
}

struct MaterialBlock<Content: View>: View {
    let material: BlockMaterial
    private let content: Content

    init(material: BlockMaterial, @ViewBuilder content: () -> Content) {
        self.material = material
        self.content = content()
    }

    var body: some View {
        content
            .foregroundStyle(material.foreground)
            .background(material.background)
            .overlay(alignment: .leading) {
                Rectangle().fill(material.accentBar).frame(width: 6)
            }
            .clipShape(RoundedRectangle(cornerRadius: Metric.rSmall, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Metric.rSmall, style: .continuous)
                    .strokeBorder(material.stroke, lineWidth: 1)
            }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red:   Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8)  & 0xFF) / 255,
                  blue:  Double( hex        & 0xFF) / 255,
                  opacity: 1)
    }
}
