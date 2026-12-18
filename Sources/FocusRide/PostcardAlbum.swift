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
                description: Text("Drive past a photographed stop to collect it. Willis Tower is near the start of Route 66."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                                Text(card.place.name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                                Text(card.date.formatted(date: .abbreviated, time: .omitted)).font(.system(size: 13)).foregroundStyle(AtlasInk.muted)
                            }.padding(7).background(.white.opacity(0.74))
                        }.buttonStyle(.plain).help("Explore " + card.place.name)
                    }
                }.padding(.horizontal, 3)
            }
        }
    }
}
