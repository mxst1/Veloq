import SwiftUI
import PhotosUI
import ImageIO

struct GarageView: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.palette) var p
    @State private var editing: Vehicle?
    @State private var deleting: Vehicle?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if app.garage.isEmpty {
                    ContentUnavailableView("Your garage is open", systemImage: "car.2", description: Text("Add a car to keep its routes, mileage, and driving time together."))
                        .padding(.vertical, 30)
                    PrimaryAction(title: "Add first vehicle", icon: "plus") { editing = Vehicle() }
                }
                ForEach(app.garage) { car in
                    let s = DriverStats(drives: app.history.filter { $0.vehicleID == car.id })
                    VStack(alignment: .leading, spacing: 14) {
                        if let data = car.photo, let image = UIImage(data: data) {
                            GeometryReader { geo in Image(uiImage: image).resizable().scaledToFill().frame(width: geo.size.width, height: 155).clipped() }.frame(height: 155)
                        }
                        HStack {
                            Caption(car.id == app.prefs.activeVehicle ? "Active vehicle" : "Garage").foregroundStyle(p.muted)
                            Spacer()
                            Menu {
                                Button("Select vehicle") { app.prefs.activeVehicle = car.id }
                                Button("Edit vehicle") { editing = car }
                                Button("Remove vehicle", role: .destructive) { deleting = car }
                            } label: { Image(systemName: "ellipsis.circle").frame(width: 44, height: 44) }.accessibilityLabel("Manage " + car.name)
                        }
                        Text(car.name).font(.title.bold()).tracking(-1)
                        let detail = [car.year, car.make, car.model, car.trim].filter { !$0.isEmpty }.joined(separator: " ")
                        if !detail.isEmpty && detail != car.name { Text(detail).foregroundStyle(p.muted) }
                        Divider()
                        HStack { DataCell(label: "Distance", value: reading(app.prefs.units.length(s.distance), digits: 1), unit: app.prefs.units.distanceLabel)
                            DataCell(label: "Drives", value: String(s.drives.count)) }
                        HStack { DataCell(label: "Drive time", value: duration(s.seconds))
                            DataCell(label: "Peak", value: reading(s.peak.map(app.prefs.units.speed)), unit: app.prefs.units.speedLabel) }
                    }.padding(16).background(p.panel, in: RoundedRectangle(cornerRadius: 10))
                }
            }.padding(18)
        }.background(p.paper).navigationTitle("Garage")
            .toolbar { if !app.garage.isEmpty { Button { editing = Vehicle() } label: { Label("Add vehicle", systemImage: "plus") } } }
            .sheet(item: $editing) { VehicleEditor(car: $0) }
            .confirmationDialog("Remove this vehicle? Its recorded drives will keep their vehicle name.", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Remove vehicle", role: .destructive) { if let deleting { app.removeVehicle(deleting.id) } }
            }
    }
}
struct VehicleEditor: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.dismiss) var dismiss
    @State var car: Vehicle
    @State private var photo: PhotosPickerItem?
    @State private var photoError = false
    @State private var loading = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Vehicle") {
                    TextField("Nickname", text: $car.nickname)
                    TextField("Manufacturer", text: $car.make)
                    TextField("Model", text: $car.model)
                    TextField("Model year", text: $car.year).keyboardType(.numberPad)
                    TextField("Trim", text: $car.trim); TextField("Vehicle type", text: $car.kind)
                    TextField("Color", text: $car.color)
                }
                Section("Photo") {
                    if let data = car.photo, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 150)
                        Button("Remove photo", role: .destructive) { car.photo = nil }
                    }
                    PhotosPicker(loading ? "Loading photo…" : "Choose photo", selection: $photo, matching: .images)
                    if photoError { Text("Couldn’t read this image. Try another photo.").font(.footnote) }
                }
                DisclosureGroup("Specifications") {
                    TextField("Engine", text: $car.engine); TextField("Horsepower", text: $car.power)
                    TextField("Torque and unit", text: $car.torque); TextField("Drivetrain", text: $car.drivetrain)
                    TextField("Transmission", text: $car.transmission); TextField("Fuel type", text: $car.fuel)
                    TextField("Modifications", text: $car.modifications, axis: .vertical)
                }
            }.navigationTitle("Vehicle details").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { if app.saveVehicle(car) { dismiss() } }
                            .disabled(car.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || loading)
                    }
                }.task(id: photo) {
                    guard let photo else { return }
                    loading = true; photoError = false
                    defer { loading = false }
                    do {
                        guard let data = try await photo.loadTransferable(type: Data.self),
                              let src = CGImageSourceCreateWithData(data as CFData, nil),
                              let thumbnail = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                                kCGImageSourceCreateThumbnailFromImageAlways: true,
                                kCGImageSourceCreateThumbnailWithTransform: true,
                                kCGImageSourceThumbnailMaxPixelSize: 1200
                              ] as CFDictionary) else { photoError = true; return }
                        try Task.checkCancellation()
                        car.photo = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.78)
                    } catch { if !Task.isCancelled { photoError = true } }
                }
        }
    }
}

