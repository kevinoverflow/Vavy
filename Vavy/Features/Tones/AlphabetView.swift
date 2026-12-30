import SwiftUI

/// Chữ cái: the Vietnamese alphabet and letter combinations, each with its sound and an example word.
struct AlphabetView: View {
    @Environment(Speaker.self) private var speaker
    @State private var selected = VietnameseAlphabet.letters[0]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            detailCard
            Eyebrow("29 chữ cái · 29 letters")
            letterGrid(VietnameseAlphabet.letters, columns: 5)
            HStack(spacing: 14) {
                legend(Palette.mint, "Nguyên âm · vowel")
                legend(Palette.surface, "Phụ âm · consonant")
            }
            Eyebrow("Phụ âm ghép · Letter combinations")
            letterGrid(VietnameseAlphabet.combinations, columns: 4)
            Text("**Mẹo · Tip:** F, J, W and Z only appear in loanwords. Tone marks sit on the vowel; see Khám phá.")
                .font(.vavy(13)).foregroundStyle(Palette.muted).lineSpacing(2)
        }
    }

    private var detailCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selected.display).font(.vavy(56, .heavy)).foregroundStyle(Palette.greenText)
                    Text("Đọc là “\(selected.name)”").font(.vavy(15, .semibold))
                }
                Spacer()
                SpeakButton(text: selected.name, size: 56, fill: Palette.green, foreground: .white,
                            label: "Play the name of \(selected.letter)")
            }
            Text(selected.sound).font(.vavy(14)).foregroundStyle(Palette.mutedStrong)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow("Ví dụ · Example")
                    Text("\(Text(selected.example).font(.vavy(22, .heavy))) \(Text("“\(selected.meaning)”").foregroundStyle(Palette.muted))")
                        .font(.vavy(15))
                }
                Spacer()
                SpeakButton(text: selected.example, label: "Play \(selected.example)")
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Palette.surfaceSunken, in: .rect(cornerRadius: 14))
        }
        .padding(20)
        .card(radius: 22)
    }

    private func letterGrid(_ letters: [VietnameseAlphabet.Letter], columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(letters) { letter in
                let isOn = letter == selected
                Button {
                    selected = letter
                    speaker.speak(letter.name)
                } label: {
                    Text(letter.display)
                        .font(.vavy(letter.letter.count == 1 ? 18 : 20, .heavy))
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(letter.isVowel ? Palette.mint : Palette.surface, in: .rect(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(isOn ? Palette.green : Palette.line, lineWidth: isOn ? 2 : 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(letter.letter), \(letter.isVowel ? "vowel" : "consonant"), as in \(letter.example)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func legend(_ fill: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4).fill(fill).frame(width: 14, height: 14)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.line))
            Text(text).font(.vavy(12)).foregroundStyle(Palette.muted)
        }
        .accessibilityHidden(true)
    }
}
