import SwiftUI

/// A bundled illustration chosen at sign up. The seed is "<group><n>": group is a sex letter (f, m, x) and an age
/// band letter (y, a, s), n is 1 to 6. The API decides the group; the pictures are DiceBear Lorelei (CC0), see tools/gen_avatars.py.
struct AvatarKey: Equatable {
    let group: String
    let n: Int

    init?(_ seed: String?) {
        guard let seed, seed.count == 3, let n = Int(seed.suffix(1)), (1...6).contains(n) else { return nil }
        let g = String(seed.prefix(2))
        guard "fmx".contains(g.first!), "yas".contains(g.last!) else { return nil }
        self.group = g; self.n = n
    }
    init(group: String, n: Int) { self.group = group; self.n = n }

    var seed: String { "\(group)\(n)" }
    var asset: String { "av-\(group.prefix(1))\(group.suffix(1))-\(n)" }
    /// The backdrop follows the picture, so a shuffle changes the colour too.
    var fill: Color { [NirColor.pink, NirColor.green, NirColor.blue][n % 3] }
}

/// The person's picture in a circle, or their initials in a circle until they have chosen one.
struct AvatarView: View {
    let seed: String?
    var name: String = ""
    var size: CGFloat = 56

    var body: some View {
        if let key = AvatarKey(seed) {
            Image(key.asset)
                .resizable().scaledToFit()
                .padding(size * 0.04)
                .frame(width: size, height: size)
                .background(key.fill, in: Circle())
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(NirColor.ink, lineWidth: NirStroke.panel))
                .accessibilityHidden(true)
        } else {
            Initials(name: name, size: size)
        }
    }
}
