import SwiftUI

// MARK: - Filter builder sections: when, where, who, album

private enum DatePeriod: String, CaseIterable, Identifiable {
    case any, year, month, week, custom, event

    var id: String { rawValue }

    var title: String {
        switch self {
        case .any: "Any time"
        case .year: "Year"
        case .month: "Month"
        case .week: "Week"
        case .custom: "From – to"
        case .event: "Event"
        }
    }
}

/// Date range, place, people and album filters for the filter builder.
struct BrowseFilterSections: View {
    @Environment(LibraryModel.self) private var model
    @Binding var criteria: FilterCriteria

    @State private var period: DatePeriod = .any
    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var weekDay = Date.now
    @State private var from = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var to = Date.now

    var body: some View {
        Section {
            Picker("Taken", selection: $period) {
                ForEach(DatePeriod.allCases) { Text($0.title).tag($0) }
            }
            switch period {
            case .any:
                EmptyView()
            case .year:
                Picker("Year", selection: $year) {
                    ForEach(model.years, id: \.self) { Text(String($0)).tag($0) }
                }
            case .month:
                Picker("Month", selection: $month) {
                    ForEach(model.months, id: \.self) { start in
                        Text(start.formatted(.dateTime.month(.wide).year())).tag(start)
                    }
                }
            case .week:
                DatePicker("Week containing", selection: $weekDay, displayedComponents: .date)
            case .custom:
                DatePicker("From", selection: $from, displayedComponents: .date)
                DatePicker("To", selection: $to, in: from..., displayedComponents: .date)
            case .event:
                NavigationLink {
                    EventPickerView { event in
                        criteria.dateFrom = event.start
                        criteria.dateTo = event.end.addingTimeInterval(1)
                        criteria.dateLabel = event.title
                    }
                } label: {
                    LabeledContent("Event", value: criteria.dateLabel ?? "Choose…")
                }
            }
        } header: {
            Text("When")
        } footer: {
            if let label = criteria.dateLabel, period != .any {
                Text("Showing items taken: \(label)")
            }
        }
        .onChange(of: period) { applyPeriod() }
        .onChange(of: year) { applyPeriod() }
        .onChange(of: month) { applyPeriod() }
        .onChange(of: weekDay) { applyPeriod() }
        .onChange(of: from) { applyPeriod() }
        .onChange(of: to) { applyPeriod() }

        Section {
            NavigationLink {
                PlacePickerView(selection: $criteria.location)
            } label: {
                LabeledContent("Place", value: criteria.location?.title ?? "Anywhere")
            }
        } header: {
            Text("Where")
        }

        Section {
            Picker("People", selection: $criteria.people) {
                Text("Anyone or no one").tag(PeopleFilter?.none)
                ForEach(PeopleFilter.allCases) { Text($0.title).tag(PeopleFilter?.some($0)) }
            }
            NavigationLink {
                AlbumPickerView(albumID: $criteria.albumID, albumTitle: $criteria.albumTitle)
            } label: {
                LabeledContent("Album", value: criteria.albumTitle ?? "Any")
            }
        } header: {
            Text("Who and album")
        } footer: {
            Text("iOS doesn't let other apps read the names in the Photos People album. To filter by a person, put their photos in an album and choose it here. Photos with people are protected unless you turn that off in Settings or switch on Include protected items.")
        }
    }

    private func applyPeriod() {
        let calendar = Calendar.current
        switch period {
        case .any:
            set(nil, nil, nil)
        case .year:
            guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
                  let end = calendar.date(byAdding: .year, value: 1, to: start) else { return }
            set(start, end, String(year))
        case .month:
            guard let end = calendar.date(byAdding: .month, value: 1, to: month) else { return }
            set(month, end, month.formatted(.dateTime.month(.wide).year()))
        case .week:
            guard let interval = calendar.dateInterval(of: .weekOfYear, for: weekDay) else { return }
            set(interval.start, interval.end, "Week of \(interval.start.formatted(.dateTime.day().month(.abbreviated).year()))")
        case .custom:
            let start = calendar.startOfDay(for: from)
            guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: to)) else { return }
            set(start, end, "\(start.formatted(date: .abbreviated, time: .omitted)) – \(to.formatted(date: .abbreviated, time: .omitted))")
        case .event:
            break // set when an event is chosen
        }
    }

    private func set(_ start: Date?, _ end: Date?, _ label: String?) {
        criteria.dateFrom = start
        criteria.dateTo = end
        criteria.dateLabel = label
    }
}

// MARK: - Pickers

struct EventPickerView: View {
    @Environment(LibraryModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onPick: (PhotoEvent) -> Void
    @State private var search = ""

    var body: some View {
        List(filteredEvents) { event in
            Button {
                onPick(event)
                dismiss()
            } label: {
                EventRow(event: event)
            }
            .buttonStyle(.plain)
        }
        .searchable(text: $search, prompt: "Place or month")
        .navigationTitle("Choose an event")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.events.isEmpty {
                ContentUnavailableView("No events yet", systemImage: "calendar",
                                       description: Text("Events appear after the library scan."))
            }
        }
    }

    private var filteredEvents: [PhotoEvent] {
        guard !search.isEmpty else { return model.events }
        return model.events.filter { "\($0.title) \($0.placeName ?? "")".localizedCaseInsensitiveContains(search) }
    }
}

struct PlacePickerView: View {
    @Environment(LibraryModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: LocationFilter?
    @State private var search = ""

    var body: some View {
        List {
            Section {
                choice("Anywhere", nil)
                choice("Has a location", .withLocation)
                choice("No location", .withoutLocation)
            }
            PlaceNamingSection()
            Section("Places") {
                ForEach(filteredPlaces) { place in
                    Button {
                        selection = .place(name: place.name, cells: place.cells)
                        dismiss()
                    } label: {
                        PlaceRow(place: place, isSelected: selection == .place(name: place.name, cells: place.cells))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .searchable(text: $search, prompt: "Place")
        .navigationTitle("Place")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choice(_ title: String, _ value: LocationFilter?) -> some View {
        Button {
            selection = value
            dismiss()
        } label: {
            HStack {
                Text(title)
                Spacer()
                if selection == value { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
    }

    private var filteredPlaces: [PlaceSummary] {
        guard !search.isEmpty else { return model.places }
        return model.places.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }
}

struct AlbumPickerView: View {
    @Environment(LibraryModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var albumID: String?
    @Binding var albumTitle: String?
    @State private var albums: [AlbumInfo] = []

    var body: some View {
        List {
            Button {
                albumID = nil
                albumTitle = nil
                dismiss()
            } label: {
                HStack {
                    Text("Any album")
                    Spacer()
                    if albumID == nil { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
            }
            Section("Albums") {
                ForEach(albums) { album in
                    Button {
                        albumID = album.id
                        albumTitle = album.title
                        dismiss()
                    } label: {
                        HStack {
                            Label(album.title, systemImage: album.isShared ? "person.2.crop.square.stack" : "rectangle.stack")
                            Spacer()
                            Text(album.count.formatted()).foregroundStyle(.secondary)
                            if albumID == album.id { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Album")
        .navigationBarTitleDisplayMode(.inline)
        .task { albums = model.albums() }
    }
}

/// Opt-in for looking up place names, shown where places are listed.
struct PlaceNamingSection: View {
    @Environment(LibraryModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if !model.settings.namePlaces {
            Section {
                Toggle("Show place names", isOn: $model.settings.namePlaces)
            } footer: {
                Text("Places are grouped on the phone into areas of about 10 km. To show town names instead of coordinates, GKleaner asks Apple Maps for the name of each area's centre. Only those approximate points are sent, never photos.")
            }
        } else if model.isNamingPlaces {
            Section {
                HStack { ProgressView(); Text("Looking up place names…") }
            }
        } else if model.unnamedPlaceCount > 0 {
            Section {
                Button("Name \(model.unnamedPlaceCount) more places") {
                    Task { await model.namePlaces() }
                }
            }
        }
    }
}

// MARK: - Rows

struct EventRow: View {
    let event: PhotoEvent

    var body: some View {
        HStack(spacing: 12) {
            ThumbnailView(assetID: event.coverID)
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                Text(event.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }
}

struct PlaceRow: View {
    let place: PlaceSummary
    var isSelected = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: place.isNamed ? "mappin.circle.fill" : "mappin.circle")
                .font(.title3)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name)
                Text(place.summary.text + (place.latest.map { " · latest \(Fmt.day($0))" } ?? ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isSelected { Image(systemName: "checkmark").foregroundStyle(.tint) }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Browse screens

struct EventListView: View {
    @Environment(LibraryModel.self) private var model
    @State private var search = ""

    var body: some View {
        List(filtered) { event in
            NavigationLink {
                AssetGridView(title: event.title,
                              criteria: FilterCriteria(sort: .oldestFirst,
                                                       dateFrom: event.start,
                                                       dateTo: event.end.addingTimeInterval(1),
                                                       dateLabel: event.title))
            } label: {
                EventRow(event: event)
            }
        }
        .searchable(text: $search, prompt: "Place or month")
        .navigationTitle("Events")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.events.isEmpty {
                ContentUnavailableView("No events yet", systemImage: "calendar",
                                       description: Text("Events appear after the library scan."))
            }
        }
    }

    private var filtered: [PhotoEvent] {
        guard !search.isEmpty else { return model.events }
        return model.events.filter { "\($0.title) \($0.placeName ?? "")".localizedCaseInsensitiveContains(search) }
    }
}

struct PlaceListView: View {
    @Environment(LibraryModel.self) private var model
    @State private var search = ""

    var body: some View {
        List {
            PlaceNamingSection()
            Section {
                ForEach(filtered) { place in
                    NavigationLink {
                        AssetGridView(title: place.name,
                                      criteria: FilterCriteria(sort: .newestFirst,
                                                               location: .place(name: place.name, cells: place.cells)))
                    } label: {
                        PlaceRow(place: place)
                    }
                }
            } footer: {
                Text("Photos without a location aren't listed here. Find them with Custom filter → Place → No location.")
            }
        }
        .searchable(text: $search, prompt: "Place")
        .navigationTitle("Places")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.places.isEmpty {
                ContentUnavailableView("No places yet", systemImage: "map",
                                       description: Text("Places appear after the library scan, for photos that have a location."))
            }
        }
    }

    private var filtered: [PlaceSummary] {
        guard !search.isEmpty else { return model.places }
        return model.places.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }
}
