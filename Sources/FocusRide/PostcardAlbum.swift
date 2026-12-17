import SwiftUI
import RideCore

struct CollectedPostcard: Identifiable {
    let place: Place
    let photo: DiscoveryPhoto
    let date: Date
    var id: String { photo.file }
}

struct PostcardAlbum: View {
    let cards: [CollectedPostcard]
    @Binding var selected: Place?
    var body: some View {
        if cards.isEmpty {
            ContentUnavailableView("Your first postcard", systemImage: "photo.on.rectangle.angled",
                description: Text("Drive past a photographed stop to collect it. Willis Tower is just down the road from the start of Route 66."))
        } else {
            ScrollView {
                LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 14) {
                    ForEach(cards) { card in
                        Button { selected = card.place } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                if let image = card.photo.image {
                                    GeometryReader { geo in
                                        Image(nsImage: image).resizable().scaledToFill()
                                            .frame(width: geo.size.width, height: 130).clipped()
                                    }.frame(height: 130)
                                }
                                Text(card.place.name).font(serif(20)).lineLimit(1)
                                Text(card.date.formatted(date: .abbreviated, time: .omitted)).font(.caption.monospaced()).foregroundStyle(Ink.muted)
                            }.padding(10).background(.white, in: RoundedRectangle(cornerRadius: 4))
                        }.buttonStyle(.plain).help("Explore " + card.place.name)
                    }
                }.padding(.horizontal, 3)
            }
        }
    }
}
