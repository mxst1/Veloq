import SwiftUI
import PhotosUI
import ImageIO
import CoreTransferable
import UniformTypeIdentifiers

struct GarageView: View {
    @EnvironmentObject private var app: Recorder
    @Environment(\.palette) private var p
    @State private var editing: Vehicle?
    let onCrew: () -> Void
    private var featured: Vehicle? { app.vehicle ?? app.garage.first }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:19) {
                HStack(alignment:.bottom) {
                    VStack(alignment:.leading,spacing:6) {
                        Caption("Your collection").foregroundStyle(p.muted)
                        Text("Garage").font(.system(.largeTitle,design:.rounded).weight(.heavy)).tracking(-1)
                    }
                    Spacer()
                    if !app.garage.isEmpty {
                        Button { editing=Vehicle() } label:{
                            Label("Add vehicle",systemImage:"plus").font(.subheadline.weight(.semibold))
                                .padding(.horizontal,12).frame(minHeight:44).background(p.panel,in:RoundedRectangle(cornerRadius:9))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("garage-add-vehicle")
                    }
                }
                if let featured {
                    hero(featured)
                    HStack(alignment:.firstTextBaseline) {
                        Text("Collection").font(.title2.bold())
                        Spacer(); Caption("\(app.garage.count) vehicles").foregroundStyle(p.muted)
                    }
                    let remainder=app.garage.filter{$0.id != featured.id}
                    if remainder.isEmpty { Text("Add another vehicle whenever you're ready.").font(.subheadline).foregroundStyle(p.muted) }
                    ForEach(remainder) { car in collectionRow(car) }
                    GaragePanel {
                        Label("Friends showcase",systemImage:"person.2.fill").font(.headline)
                        Text("Choose what friends can see. Photos and private records stay here.").font(.caption).foregroundStyle(p.muted)
                        Button { onCrew() } label:{
                            HStack { Text("Open Crew").font(.subheadline.weight(.semibold)); Spacer(); Image(systemName:"arrow.turn.up.right") }
                                .frame(minHeight:44).contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(p.accent).accessibilityIdentifier("garage-open-crew")
                    }
                } else {
                    GaragePanel {
                        GarageArtwork(car:Vehicle(color:"Graphite"),large:true).frame(height:175).clipShape(RoundedRectangle(cornerRadius:9))
                        Text("Make it yours.").font(.title2.bold())
                        Text("Your cars, specs, service history and recorded drives in one place. Start with a nickname or add a photo.").font(.subheadline).foregroundStyle(p.muted)
                        PrimaryAction(title:"Add first vehicle",icon:"plus") { editing=Vehicle() }
                    }
                }
            }.padding(18).padding(.bottom,12)
        }.background(p.paper).navigationTitle("Garage").toolbar(.hidden,for:.navigationBar)
        .sheet(item:$editing) { VehicleEditor(car:$0) }
    }
    private func hero(_ car: Vehicle) -> some View {
        let record=VehicleGarageSnapshot(vehicle:car,drives:app.history)
        let active=car.id == app.prefs.activeVehicle
        return VStack(alignment:.leading,spacing:0) {
            GarageArtwork(car:car,large:true).frame(height:190)
                .overlay(alignment:.topLeading) {
                    HStack(spacing:6) {
                        Circle().fill(active ? p.accent : Color.white.opacity(0.6)).frame(width:7,height:7)
                        Text(active ? "ACTIVE VEHICLE" : "FEATURED VEHICLE").font(.caption2.bold()).tracking(1)
                    }.padding(.horizontal,10).padding(.vertical,8).foregroundStyle(.white)
                        .background(Color.black.opacity(0.72),in:Capsule()).padding(12)
                }
            VStack(alignment:.leading,spacing:14) {
                HStack(alignment:.top) {
                    VStack(alignment:.leading,spacing:4) {
                        Text(car.name).font(.system(.title2,design:.rounded).weight(.bold)).lineLimit(3)
                        Text(garageSubtitle(car)).font(.subheadline).foregroundStyle(p.muted)
                    }
                    Spacer(minLength:8)
                    Image(systemName:"key.horizontal.fill").foregroundStyle(p.accent).padding(10)
                        .background(p.accent.opacity(0.12),in:RoundedRectangle(cornerRadius:8)).accessibilityHidden(true)
                }
                Divider()
                HStack(spacing:8) {
                    GarageMetric(title:"Recorded",value:reading(app.prefs.units.length(record.totals.distance),digits:1),unit:app.prefs.units.distanceLabel)
                    GarageMetric(title:"Trips",value:record.totals.tripCount.formatted())
                    GarageMetric(title:"Time",value:duration(record.totals.seconds))
                }
                NavigationLink { GarageVehicleDetail(id:car.id,onCrew:onCrew) } label:{
                    HStack { Text("Open vehicle").font(.headline); Spacer(); Image(systemName:"arrow.up.right").font(.headline) }
                        .padding(.horizontal,15).frame(minHeight:48).foregroundStyle(p.buttonInk)
                        .background(p.accent,in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("garage-open-\(car.name)")
            }.padding(16)
        }.background(p.panel,in:RoundedRectangle(cornerRadius:13)).clipShape(RoundedRectangle(cornerRadius:13))
            .overlay { RoundedRectangle(cornerRadius:13).strokeBorder(p.line,lineWidth:0.6) }
    }
    private func collectionRow(_ car: Vehicle) -> some View {
        let record=VehicleGarageSnapshot(vehicle:car,drives:app.history)
        return NavigationLink { GarageVehicleDetail(id:car.id,onCrew:onCrew) } label:{
            HStack(spacing:12) {
                GarageArtwork(car:car,large:false).frame(width:105,height:74).clipShape(RoundedRectangle(cornerRadius:8))
                VStack(alignment:.leading,spacing:5) {
                    Text(car.name).font(.headline).lineLimit(2)
                    Text(garageSubtitle(car)).font(.caption).foregroundStyle(p.muted).lineLimit(2)
                    Text("\(reading(app.prefs.units.length(record.totals.distance),digits:1)) \(app.prefs.units.distanceLabel) · \(record.totals.tripCount) trips")
                        .font(.caption.monospacedDigit()).foregroundStyle(p.muted)
                }
                Spacer(minLength:3); Image(systemName:"chevron.right").font(.caption).foregroundStyle(p.muted)
            }.padding(11).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                .background(p.panel,in:RoundedRectangle(cornerRadius:10))
        }.buttonStyle(.plain).accessibilityIdentifier("garage-open-\(car.name)")
    }
}
private func garageSubtitle(_ car: Vehicle) -> String {
    let detail=[car.year,car.make,car.model,car.trim].filter{ !$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }.joined(separator:" ")
    return detail.isEmpty || detail == car.name ? (car.kind.isEmpty ? "Personal vehicle" : car.kind) : detail
}
private struct GaragePanel<Content:View>: View {
    @Environment(\.palette) private var p
    @ViewBuilder let content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:13){ content }
            .padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(p.panel,in:RoundedRectangle(cornerRadius:11))
            .overlay { RoundedRectangle(cornerRadius:11).strokeBorder(p.line,lineWidth:0.5) }
    }
}
private struct GarageMetric:View {
    @Environment(\.palette) private var p
    let title:String
    let value:String
    var unit=""
    var body:some View {
        VStack(alignment:.leading,spacing:5) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).tracking(0.8).foregroundStyle(p.muted)
            Text(value).font(.system(.title3,design:.monospaced).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
            if !unit.isEmpty { Text(unit).font(.caption2).foregroundStyle(p.muted) }
        }.frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
            .accessibilityLabel(title).accessibilityValue([value,unit].filter{!$0.isEmpty}.joined(separator:" "))
    }
}

// Original generic automotive illustration, not a rendering of any specific model.
private struct GaragePaint:Identifiable {
    let id:String
    let color:Color
    static var all:[GaragePaint] {
        [.init(id:"Graphite",color:Color(red:0.37,green:0.41,blue:0.46)),
         .init(id:"Midnight",color:Color(red:0.20,green:0.27,blue:0.38)),
         .init(id:"Crimson",color:Color(red:0.75,green:0.15,blue:0.20)),
         .init(id:"Copper",color:Color(red:0.90,green:0.42,blue:0.19)),
         .init(id:"Pearl",color:Color(red:0.85,green:0.87,blue:0.89)),
         .init(id:"Sage",color:Color(red:0.27,green:0.53,blue:0.43)),
         .init(id:"Ocean",color:Color(red:0.18,green:0.39,blue:0.68)),
         .init(id:"Violet",color:Color(red:0.48,green:0.35,blue:0.68))]
    }
    static func resolve(_ name:String)->Color {
        let key=name.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if let x=all.first(where:{$0.id.lowercased()==key}) { return x.color }
        switch key {
        case "black":return all[1].color
        case "red":return all[2].color
        case "orange","yellow","gold":return all[3].color
        case "silver","white":return all[4].color
        case "green":return all[5].color
        case "blue":return all[6].color
        case "purple":return all[7].color
        default:return all[0].color
        }
    }
}
private struct GarageArtwork:View {
    let car:Vehicle
    let large:Bool
    @Environment(\.palette) private var p
    var body:some View {
        GeometryReader { geo in
            if let photo=car.photo,let image=UIImage(data:photo) {
                Image(uiImage:image).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped()
            } else {
                ZStack(alignment:.bottomLeading) {
                    GarageSilhouette(paint:GaragePaint.resolve(car.color),kind:car.kind,accent:p.accent)
                    if large { Text("STUDIO / GENERIC PROFILE").font(.system(size:9,weight:.semibold,design:.monospaced)).tracking(1.2)
                        .foregroundStyle(.white.opacity(0.58)).padding(12) }
                }
            }
        }.accessibilityHidden(true)
    }
}
private struct GarageSilhouette:View {
    let paint:Color
    let kind:String
    let accent:Color
    var body:some View {
        Canvas { context,size in
            context.fill(Path(CGRect(origin:.zero,size:size)),with:.color(Color(red:0.065,green:0.078,blue:0.095)))
            let scale=min(size.width/320,size.height/156)
            var g=context
            g.translateBy(x:(size.width-320*scale)/2,y:(size.height-156*scale)/2); g.scaleBy(x:scale,y:scale)
            let tall=["suv","truck","van","wagon"].contains{ kind.localizedCaseInsensitiveContains($0) }
            let roof:CGFloat=tall ? 34 : 49
            let rear:CGFloat=tall ? 218 : 205
            let baseline:CGFloat=119
            for x in stride(from:20,through:300,by:28) {
                var l=Path(); l.move(to:CGPoint(x:x,y:24)); l.addLine(to:CGPoint(x:x,y:139))
                g.stroke(l,with:.color(.white.opacity(0.04)),lineWidth:0.7)
            }
            for y in stride(from:27,through:139,by:28) {
                var l=Path(); l.move(to:CGPoint(x:20,y:y)); l.addLine(to:CGPoint(x:300,y:y))
                g.stroke(l,with:.color(.white.opacity(0.04)),lineWidth:0.7)
            }
            var floor=Path(); floor.move(to:CGPoint(x:26,y:138)); floor.addLine(to:CGPoint(x:294,y:138))
            g.stroke(floor,with:.color(.white.opacity(0.17)),lineWidth:1)
            g.fill(Path(ellipseIn:CGRect(x:28,y:121,width:264,height:18)),with:.color(.black.opacity(0.55)))
            var shell=Path()
            shell.move(to:CGPoint(x:28,y:108)); shell.addQuadCurve(to:CGPoint(x:42,y:86),control:CGPoint(x:25,y:91))
            shell.addLine(to:CGPoint(x:89,y:76)); shell.addQuadCurve(to:CGPoint(x:130,y:roof),control:CGPoint(x:108,y:roof+4))
            shell.addLine(to:CGPoint(x:rear,y:roof)); shell.addQuadCurve(to:CGPoint(x:250,y:76),control:CGPoint(x:rear+22,y:roof+2))
            shell.addLine(to:CGPoint(x:277,y:84)); shell.addQuadCurve(to:CGPoint(x:294,y:108),control:CGPoint(x:289,y:88))
            shell.addLine(to:CGPoint(x:291,y:baseline)); shell.addLine(to:CGPoint(x:30,y:baseline)); shell.closeSubpath()
            g.fill(shell,with:.color(paint)); g.stroke(shell,with:.color(.white.opacity(0.32)),lineWidth:1.2)
            var glass=Path()
            glass.move(to:CGPoint(x:108,y:76)); glass.addQuadCurve(to:CGPoint(x:133,y:roof+6),control:CGPoint(x:120,y:roof+11))
            glass.addLine(to:CGPoint(x:rear-3,y:roof+6)); glass.addQuadCurve(to:CGPoint(x:239,y:76),control:CGPoint(x:rear+15,y:roof+10)); glass.closeSubpath()
            g.fill(glass,with:.color(Color(red:0.055,green:0.09,blue:0.12))); g.stroke(glass,with:.color(.white.opacity(0.26)),lineWidth:1)
            var pillar=Path(); pillar.move(to:CGPoint(x:171,y:roof+6)); pillar.addLine(to:CGPoint(x:174,y:77))
            g.stroke(pillar,with:.color(.white.opacity(0.22)),lineWidth:2)
            var crease=Path(); crease.move(to:CGPoint(x:39,y:92)); crease.addQuadCurve(to:CGPoint(x:272,y:89),control:CGPoint(x:168,y:81))
            g.stroke(crease,with:.color(.white.opacity(0.35)),style:StrokeStyle(lineWidth:1.4,lineCap:.round))
            var sill=Path(); sill.move(to:CGPoint(x:97,y:114)); sill.addLine(to:CGPoint(x:225,y:114))
            g.stroke(sill,with:.color(.black.opacity(0.36)),lineWidth:2)
            for x in [CGFloat(79),CGFloat(246)] {
                let tire=Path(ellipseIn:CGRect(x:x-19,y:baseline-19,width:38,height:38))
                g.fill(tire,with:.color(.black)); g.stroke(tire,with:.color(.white.opacity(0.2)),lineWidth:1)
                let rim=Path(ellipseIn:CGRect(x:x-11,y:baseline-11,width:22,height:22))
                g.fill(rim,with:.color(Color(red:0.24,green:0.28,blue:0.33))); g.stroke(rim,with:.color(.white.opacity(0.45)),lineWidth:1)
                for angle in stride(from:0.0,to:Double.pi*2,by:Double.pi/3) {
                    var spoke=Path(); spoke.move(to:CGPoint(x:x,y:baseline))
                    spoke.addLine(to:CGPoint(x:x+CGFloat(cos(angle))*9,y:baseline+CGFloat(sin(angle))*9))
                    g.stroke(spoke,with:.color(.white.opacity(0.55)),lineWidth:1.2)
                }
            }
            var light=Path(); light.move(to:CGPoint(x:33,y:94)); light.addLine(to:CGPoint(x:50,y:91))
            g.stroke(light,with:.color(.white.opacity(0.85)),style:StrokeStyle(lineWidth:3,lineCap:.round))
            var tail=Path(); tail.move(to:CGPoint(x:278,y:94)); tail.addLine(to:CGPoint(x:289,y:97))
            g.stroke(tail,with:.color(accent),style:StrokeStyle(lineWidth:3,lineCap:.round))
        }
    }
}


private enum GaragePage:String,CaseIterable { case overview="Overview",service="Service",history="History" }
private struct GarageVehicleDetail:View {
    @EnvironmentObject private var app:Recorder
    @EnvironmentObject private var social:SocialStore
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var page=GaragePage.overview
    @State private var editing:Vehicle?
    @State private var maintenanceEdit:MaintenanceEntry?
    @State private var removingVehicle=false
    @State private var showShared=false
    @State private var removingMaintenance:MaintenanceEntry?
    let id:UUID
    let onCrew:()->Void
    var body:some View {
        Group {
            if let car=app.garage.first(where:{$0.id==id}) {
                let record=VehicleGarageSnapshot(vehicle:car,drives:app.history)
                VStack(spacing:0) {
                    Picker("Vehicle section",selection:$page) {
                        ForEach(GaragePage.allCases,id:\.self){ Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).accessibilityIdentifier("garage-detail-section").padding(.horizontal,18).padding(.vertical,8)
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:18) {
                            switch page {
                            case .overview:overview(car,record:record)
                            case .service:service(car)
                            case .history:history(record)
                            }
                        }.padding(18).padding(.bottom,16)
                    }.id(page)
                }.navigationTitle(car.name).navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement:.primaryAction) {
                            Menu {
                                Button("Edit vehicle",systemImage:"pencil"){editing=car}
                                Button("Remove vehicle",systemImage:"trash",role:.destructive){removingVehicle=true}
                            } label:{ Image(systemName:"ellipsis.circle").frame(width:44,height:44).contentShape(Rectangle()) }
                                .accessibilityLabel("Vehicle actions").accessibilityIdentifier("garage-vehicle-actions")
                        }
                    }
                    .sheet(item:$editing){VehicleEditor(car:$0)}
                    .sheet(item:$maintenanceEdit){MaintenanceEditor(entry:$0,vehicleID:id)}
                    .sheet(isPresented:$showShared){SocialGarageView()}
                    .confirmationDialog("Remove this vehicle?",isPresented:$removingVehicle,titleVisibility:.visible) {
                        Button("Remove vehicle",role:.destructive){
                            app.removeVehicle(id)
                            if !app.garage.contains(where:{$0.id==id}){dismiss()}
                        }
                        Button("Cancel",role:.cancel){}
                    } message:{
                        Text("Recorded drives retain the vehicle name. Its local profile, photo, private notes and service log are removed. Unpublish any shared Crew card separately.")
                    }
                    .confirmationDialog("Remove this service entry?",isPresented:Binding(get:{removingMaintenance != nil},set:{if !$0{removingMaintenance=nil}}),titleVisibility:.visible) {
                        Button("Remove entry",role:.destructive){
                            if let entry=removingMaintenance{_=app.removeMaintenance(entry.id,for:id)}
                            removingMaintenance=nil
                        }
                        Button("Cancel",role:.cancel){}
                    }
            } else { ContentUnavailableView("Vehicle removed",systemImage:"car.side",description:Text("Recorded drives remain in History.")) }
        }.background(p.paper).toolbar(.visible,for:.navigationBar)
    }
    @ViewBuilder private func overview(_ car:Vehicle,record:VehicleGarageSnapshot)->some View {
        VStack(alignment:.leading,spacing:0) {
            GarageArtwork(car:car,large:true).frame(height:165)
            VStack(alignment:.leading,spacing:12) {
                HStack(alignment:.top) {
                    VStack(alignment:.leading,spacing:5) {
                        Caption(id==app.prefs.activeVehicle ? "Active vehicle":"Your garage").foregroundStyle(p.accent)
                        Text(car.name).font(.title.bold())
                        Text(garageSubtitle(car)).font(.subheadline).foregroundStyle(p.muted)
                    }
                    Spacer()
                    Button{editing=car}label:{Image(systemName:"pencil").frame(width:44,height:44).background(p.paper,in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())}
                        .buttonStyle(.plain).accessibilityLabel("Edit vehicle").accessibilityIdentifier("garage-edit")
                }
                if id != app.prefs.activeVehicle {
                    PrimaryAction(title:"Use for next drive",icon:"key.horizontal"){app.prefs.activeVehicle=id}
                        .accessibilityIdentifier("garage-select-active")
                } else {
                    Label("Selected for your next drive",systemImage:"checkmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(p.accent)
                        .accessibilityIdentifier("garage-selected-active")
                }
            }.padding(16)
        }.background(p.panel,in:RoundedRectangle(cornerRadius:11)).clipShape(RoundedRectangle(cornerRadius:11))
        GaragePanel {
            Caption("On the record").foregroundStyle(p.muted)
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Text(reading(app.prefs.units.length(record.totals.distance),digits:1)).font(.system(.largeTitle,design:.monospaced).weight(.bold)).minimumScaleFactor(0.6).lineLimit(1)
                Text(app.prefs.units.distanceLabel).foregroundStyle(p.muted); Spacer()
            }.accessibilityElement(children:.combine).accessibilityIdentifier("garage-recorded-distance")
            Text("Measured distance from this vehicle's completed trips.").font(.caption).foregroundStyle(p.muted)
            Divider()
            HStack {
                GarageMetric(title:"Trips",value:record.totals.tripCount.formatted())
                GarageMetric(title:"Drive time",value:duration(record.totals.seconds))
            }
            if let meter=car.odometerMeters {
                Divider()
                HStack {
                    VStack(alignment:.leading,spacing:4) {
                        Caption("Odometer").foregroundStyle(p.muted)
                        Text("\(reading(app.prefs.units.length(meter),digits:1)) \(app.prefs.units.distanceLabel)").font(.headline.monospacedDigit())
                    }
                    Spacer(); Text("Manual").font(.caption).foregroundStyle(p.muted)
                }.accessibilityElement(children:.combine).accessibilityIdentifier("garage-manual-odometer")
            } else { Text("Add a manual odometer reading in Edit. Recorded distance stays separate.").font(.caption).foregroundStyle(p.muted) }
        }
        specifications(car)
        GaragePanel {
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Caption("Milestones").foregroundStyle(p.muted)
                    Text("\(record.unlockedCount) of \(record.achievements.count) recorded").font(.headline)
                }
                Spacer(); Image(systemName:"medal.fill").font(.title2).foregroundStyle(p.accent)
            }
            ForEach(record.achievements){ item in
                HStack(spacing:11) {
                    Image(systemName:item.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(item.isUnlocked ? p.accent:p.muted)
                        .frame(width:38,height:38).background(p.paper,in:RoundedRectangle(cornerRadius:7))
                    VStack(alignment:.leading,spacing:4) {
                        Text(item.title).font(.subheadline.weight(.semibold)); Text(item.detail).font(.caption).foregroundStyle(p.muted)
                    }
                    Spacer(); Image(systemName:item.isUnlocked ? "checkmark.seal.fill":"lock").font(.caption).foregroundStyle(item.isUnlocked ? p.accent:p.muted)
                }
            }
            Text("Calculated from this car's saved drives. No speed rankings or live challenges.").font(.caption).foregroundStyle(p.muted)
        }
        GaragePanel {
            Caption("Friends showcase").foregroundStyle(p.muted)
            Label("Private by default",systemImage:"lock.shield").font(.headline)
            Text("Choose a vehicle card to publish to accepted friends. Only label, make and model can be shared—not photos, specs, odometer, maintenance or drives.").font(.footnote).foregroundStyle(p.muted)
            Button {
                if social.user != nil {showShared=true} else {onCrew()}
            } label:{
                HStack {Text(social.user != nil ? "Manage shared cards":"Open Crew to sign in").font(.subheadline.weight(.semibold));Spacer();Image(systemName:"arrow.turn.up.right")}
                    .frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(p.accent).accessibilityIdentifier("garage-share-card")
        }
    }
    private func specifications(_ car:Vehicle)->some View {
        let fields=[("Year",car.year),("Make",car.make),("Model",car.model),("Trim",car.trim),("Body",car.kind),("Paint",car.color),("Engine",car.engine),("Power",car.power),("Torque",car.torque),("Drivetrain",car.drivetrain),("Transmission",car.transmission),("Fuel",car.fuel)].filter{!$0.1.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
        return GaragePanel {
            HStack {
                Caption("Build sheet").foregroundStyle(p.muted);Spacer()
                Button("Edit"){editing=car}.font(.caption.weight(.semibold)).foregroundStyle(p.accent)
            }
            if fields.isEmpty && car.specifications.isEmpty {
                Text("No specifications added yet. Add anything you want to keep on record.").font(.subheadline).foregroundStyle(p.muted)
            } else {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:128),alignment:.leading)],alignment:.leading,spacing:14) {
                    ForEach(fields.indices,id:\.self){index in SpecValue(title:fields[index].0,value:fields[index].1)}
                    ForEach(car.specifications){item in SpecValue(title:item.name,value:item.value)}
                }
            }
            if !car.modifications.isEmpty {Divider();Caption("Modifications").foregroundStyle(p.muted);Text(car.modifications).font(.subheadline)}
            if !car.privateNotes.isEmpty {Divider();Caption("Private notes").foregroundStyle(p.muted);Text(car.privateNotes).font(.subheadline)}
        }.accessibilityIdentifier("garage-build-sheet")
    }
    @ViewBuilder private func service(_ car:Vehicle)->some View {
        let entries=car.maintenance.sorted{$0.date > $1.date}
        GaragePanel {
            Caption("Service book").foregroundStyle(p.muted)
            Text(entries.count.formatted()).font(.system(.largeTitle,design:.monospaced).weight(.bold))
            Text(entries.count==1 ? "Service record":"Service records").font(.subheadline).foregroundStyle(p.muted)
            if let latest=entries.first {
                HStack {Text("Last recorded service").font(.caption).foregroundStyle(p.muted);Spacer();Text(latest.date.formatted(date:.abbreviated,time:.omitted)).font(.caption.weight(.semibold))}
            }
            PrimaryAction(title:"Add service entry",icon:"wrench.and.screwdriver"){maintenanceEdit=MaintenanceEntry()}
                .accessibilityIdentifier("garage-add-service").disabled(entries.count>=1000)
            Text("A private log of work you enter yourself. Veloq does not infer mechanical condition or maintenance intervals.").font(.footnote).foregroundStyle(p.muted)
        }
        if entries.isEmpty {GaragePanel {Label("Your service book is empty",systemImage:"wrench").font(.headline);Text("Record maintenance when it happens.").font(.subheadline).foregroundStyle(p.muted)}}
        ForEach(entries){entry in
            GaragePanel {
                HStack(alignment:.top,spacing:12) {
                    Image(systemName:"wrench.and.screwdriver.fill").font(.title3).foregroundStyle(p.accent)
                        .frame(width:42,height:42).background(p.accent.opacity(0.12),in:RoundedRectangle(cornerRadius:8))
                    VStack(alignment:.leading,spacing:5) {
                        Text(entry.title).font(.headline)
                        Text(entry.date.formatted(date:.abbreviated,time:.omitted)).font(.caption).foregroundStyle(p.muted)
                        if let meter=entry.odometerMeters {Text("\(reading(app.prefs.units.length(meter),digits:1)) \(app.prefs.units.distanceLabel) odometer").font(.caption.monospacedDigit()).foregroundStyle(p.muted)}
                    }
                    Spacer(minLength:3)
                    Menu {
                        Button("Edit entry",systemImage:"pencil"){maintenanceEdit=entry}
                        Button("Remove entry",systemImage:"trash",role:.destructive){removingMaintenance=entry}
                    } label:{Image(systemName:"ellipsis.circle").frame(width:44,height:44).contentShape(Rectangle())}.accessibilityLabel("Manage \(entry.title)")
                }
                if !entry.notes.isEmpty {Text(entry.notes).font(.subheadline).foregroundStyle(p.muted)}
            }
        }
    }
    @ViewBuilder private func history(_ record:VehicleGarageSnapshot)->some View {
        GaragePanel {
            Caption("Recorded travel").foregroundStyle(p.muted)
            HStack {
                GarageMetric(title:"Distance",value:reading(app.prefs.units.length(record.totals.distance),digits:1),unit:app.prefs.units.distanceLabel)
                GarageMetric(title:"Trips",value:record.totals.tripCount.formatted())
                GarageMetric(title:"Time",value:duration(record.totals.seconds))
            }
            Text("Saved outings, including sessions without a usable route. Only measured trips contribute to totals.").font(.footnote).foregroundStyle(p.muted)
        }
        if record.history.isEmpty {
            GaragePanel {Label("No drives for this vehicle yet",systemImage:"point.topleft.down.to.point.bottomright.curvepath").font(.headline);Text("Select this vehicle for your next drive.").font(.subheadline).foregroundStyle(p.muted)}
        }
        ForEach(record.history){drive in
            NavigationLink {DriveDetail(id:drive.id)} label:{
                HStack {
                    Image(systemName:"point.topleft.down.to.point.bottomright.curvepath").foregroundStyle(p.accent)
                    DriveRow(drive:drive);Image(systemName:"chevron.right").font(.caption).foregroundStyle(p.muted)
                }.padding(14).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle()).background(p.panel,in:RoundedRectangle(cornerRadius:9))
            }.buttonStyle(.plain).accessibilityIdentifier("garage-drive-\(drive.id.uuidString)")
        }
    }
}
private struct SpecValue:View {
    @Environment(\.palette) private var p
    let title:String
    let value:String
    var body:some View {
        VStack(alignment:.leading,spacing:5) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(p.muted)
            Text(value).font(.subheadline.weight(.medium)).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}


private func odoInput(_ metres:Double?,units:UnitSystem)->String {
    guard let metres else {return ""}
    return units.length(metres).formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
}
private func odoMeters(_ text:String,units:UnitSystem)->Double? {
    let clean=text.trimmingCharacters(in:.whitespacesAndNewlines)
    guard !clean.isEmpty else{return nil}
    let normalized=clean.replacingOccurrences(of:Locale.current.decimalSeparator ?? ".",with:".")
    guard normalized.utf8.allSatisfy({(48...57).contains($0) || $0==46}),let value=Double(normalized),value.isFinite,value>=0 else{return nil}
    let meters=value/units.length(1)
    return (0...GarageValidation.maxOdometerMeters).contains(meters) ? meters:nil
}
private func odoValid(_ text:String,units:UnitSystem)->Bool {
    text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || odoMeters(text,units:units) != nil
}

struct VehicleEditor:View {
    @EnvironmentObject private var app:Recorder
    @Environment(\.dismiss) private var dismiss
    @State var car:Vehicle
    @State private var photo:PhotosPickerItem?
    @State private var photoError=false
    @State private var loading=false
    @State private var initialized=false
    @State private var odometer=""
    @State private var initialOdometer=""
    var body:some View {
        NavigationStack {
            Form {
                Section("Vehicle") {
                    TextField("Nickname",text:$car.nickname)
                    TextField("Manufacturer",text:$car.make)
                    TextField("Model",text:$car.model)
                    TextField("Model year",text:$car.year).keyboardType(.numberPad)
                    TextField("Trim",text:$car.trim);TextField("Vehicle type",text:$car.kind)
                }
                Section("Appearance") {
                    GarageArtwork(car:car,large:true).frame(height:150).clipShape(RoundedRectangle(cornerRadius:8))
                        .listRowInsets(EdgeInsets(top:10,leading:10,bottom:10,trailing:10))
                    TextField("Color",text:$car.color)
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack(spacing:8) {
                            ForEach(GaragePaint.all){ swatch in
                                Button {car.color=swatch.id}label:{
                                    ZStack {
                                        Circle().fill(swatch.color).frame(width:30,height:30)
                                        if car.color==swatch.id {Image(systemName:"checkmark").font(.caption.bold()).foregroundStyle(.white).shadow(radius:1)}
                                    }.frame(width:44,height:44).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityLabel(swatch.id)
                                    .accessibilityAddTraits(car.color==swatch.id ? [.isSelected]:[])
                                    .accessibilityIdentifier("garage-paint-\(swatch.id)")
                            }
                        }
                    }
                    if car.photo != nil {Button("Remove photo",role:.destructive){car.photo=nil;photo=nil;loading=false;photoError=false}}
                    PhotosPicker(loading ? "Preparing photo…":"Choose photo",selection:$photo,matching:.images)
                    if photoError {Text("Couldn't prepare this image. Try a smaller photo; your previous image was kept.").font(.footnote).foregroundStyle(.secondary)}
                    Text("A generic studio illustration is used until you choose a photo. Photos stay on this phone and are not included in shared Crew cards.").font(.footnote)
                }
                Section("Odometer (optional)") {
                    TextField("Manual reading (\(app.prefs.units.distanceLabel))",text:$odometer).keyboardType(.decimalPad)
                        .accessibilityIdentifier("garage-odometer-input")
                    Text("Your manual reading is separate from recorded distance and never increases automatically.").font(.footnote)
                    if !odoValid(odometer,units:app.prefs.units){Text("Enter a valid nonnegative reading.").font(.footnote).foregroundStyle(.red)}
                }
                Section("Build sheet") {
                    DisclosureGroup("Specifications") {
                        TextField("Engine",text:$car.engine);TextField("Horsepower",text:$car.power)
                        TextField("Torque and unit",text:$car.torque);TextField("Drivetrain",text:$car.drivetrain)
                        TextField("Transmission",text:$car.transmission);TextField("Fuel type",text:$car.fuel)
                        TextField("Modifications",text:$car.modifications,axis:.vertical)
                    }
                    ForEach($car.specifications){$spec in
                        VStack(alignment:.leading,spacing:5) {
                            TextField("Specification name",text:$spec.name)
                            TextField("Value",text:$spec.value)
                            Button("Remove specification",role:.destructive){car.specifications.removeAll{$0.id==spec.id}}.font(.caption)
                        }
                    }
                    Button("Add custom specification"){car.specifications.append(VehicleSpecification())}
                        .disabled(car.specifications.count>=GarageValidation.maxCustomSpecifications)
                }
                Section("Private notes") {
                    TextField("Notes",text:$car.privateNotes,axis:.vertical).lineLimit(3...6)
                    Text("Specifications, notes, and odometer readings stay private.").font(.footnote)
                }
                if let problem=car.garageValidationMessage {Text(problem).font(.footnote).foregroundStyle(.red)}
            }.navigationTitle("Vehicle details").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}}
                    ToolbarItem(placement:.confirmationAction){
                        Button("Save"){
                            if odometer != initialOdometer { car.odometerMeters=odoMeters(odometer,units:app.prefs.units) }
                            if app.saveVehicle(car){dismiss()}
                        }.disabled(car.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || loading || !odoValid(odometer,units:app.prefs.units) || car.garageValidationMessage != nil)
                    }
                }.onAppear {
                    if !initialized{odometer=odoInput(car.odometerMeters,units:app.prefs.units);initialOdometer=odometer;initialized=true}
                }.task(id:photo) {
                    guard let photo else {loading=false;return}
                    loading=true;photoError=false
                    defer{if !Task.isCancelled{loading=false}}
                    do {
                        guard let staged=try await photo.loadTransferable(type:GaragePhotoFile.self) else{throw GaragePhotoError.unreadable}
                        defer{try? FileManager.default.removeItem(at:staged.url)}
                        let url=staged.url
                        let jpeg=try await Task.detached(priority:.userInitiated){try garageJPEG(url)}.value
                        try Task.checkCancellation();car.photo=jpeg
                    } catch {if !Task.isCancelled{photoError=true}}
                }
        }
    }
}

// File-only transfer and bounded thumbnail generation. Never decode the full
// Photos asset into Data first, never preserve its EXIF/GPS metadata.
private enum GaragePhotoError:Error {case unreadable,tooLarge}
private final class GaragePhotoFile:Transferable,@unchecked Sendable {
    let url:URL
    init(url:URL){self.url=url}
    deinit{try? FileManager.default.removeItem(at:url)}
    static var transferRepresentation:some TransferRepresentation {
        FileRepresentation(importedContentType:.image){received in
            let properties=try received.file.resourceValues(forKeys:[.fileSizeKey])
            guard let size=properties.fileSize,size>0,size<=64*1024*1024 else{throw GaragePhotoError.tooLarge}
            let staged=FileManager.default.temporaryDirectory.appendingPathComponent("veloq-photo-\(UUID().uuidString).image")
            do{try FileManager.default.copyItem(at:received.file,to:staged)}
            catch{try? FileManager.default.removeItem(at:staged);throw error}
            return GaragePhotoFile(url:staged)
        }
    }
}
private func garageJPEG(_ url:URL)throws->Data {
    guard let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
          let image=CGImageSourceCreateThumbnailAtIndex(source,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:1200,kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
    else{throw GaragePhotoError.unreadable}
    for quality in [0.82,0.66,0.48,0.3,0.2] {
        let bytes=NSMutableData()
        guard let dest=CGImageDestinationCreateWithData(bytes as CFMutableData,UTType.jpeg.identifier as CFString,1,nil)
        else{throw GaragePhotoError.unreadable}
        CGImageDestinationAddImage(dest,image,[kCGImageDestinationLossyCompressionQuality:quality] as CFDictionary)
        if CGImageDestinationFinalize(dest),bytes.length<=GarageValidation.maxNewPhotoBytes{return bytes as Data}
    }
    throw GaragePhotoError.tooLarge
}

private struct MaintenanceEditor:View {
    @EnvironmentObject private var app:Recorder
    @Environment(\.dismiss) private var dismiss
    @State var entry:MaintenanceEntry
    let vehicleID:UUID
    @State private var odometer=""
    @State private var initialOdometer=""
    @State private var initialized=false
    var body:some View {
        NavigationStack {
            Form {
                Section("Work recorded") {
                    TextField("Service title",text:$entry.title).accessibilityIdentifier("garage-service-title")
                    DatePicker("Service date",selection:$entry.date,in:...Date(),displayedComponents:.date)
                    TextField("Odometer (\(app.prefs.units.distanceLabel), optional)",text:$odometer).keyboardType(.decimalPad)
                        .accessibilityIdentifier("garage-service-odometer")
                }
                Section("Notes"){TextField("Work performed or parts",text:$entry.notes,axis:.vertical).lineLimit(3...6)}
                Section{Text("Only the information you enter is saved in this vehicle's private maintenance log.").font(.footnote)}
            }.navigationTitle("Service entry").navigationBarTitleDisplayMode(.inline)
                .onAppear {
                    if !initialized{odometer=odoInput(entry.odometerMeters,units:app.prefs.units);initialOdometer=odometer;initialized=true}
                }.toolbar {
                    ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}}
                    ToolbarItem(placement:.confirmationAction){
                        Button("Save"){
                            if odometer != initialOdometer{entry.odometerMeters=odoMeters(odometer,units:app.prefs.units)}
                            if app.saveMaintenance(entry,for:vehicleID){dismiss()}
                        }.disabled(!entry.isValid || !odoValid(odometer,units:app.prefs.units))
                    }
                }
        }
    }
}

#if DEBUG
/// Synthetic isolated QA, no user's real vehicle, GPS history or photos.
@MainActor enum GarageFixture {
    static func seed(_ app:Recorder){
        guard ProcessInfo.processInfo.arguments.contains("-ui-isolated"),ProcessInfo.processInfo.arguments.contains("-ui-garage-fixture"),
              app.storeReady,app.garage.isEmpty,app.history.isEmpty else{return}
        var car=Vehicle()
        car.nickname="Nightshift";car.make="Aster";car.model="GT";car.year="2022";car.kind="Coupe";car.color="Crimson"
        car.engine="2.0L turbo";car.power="260 hp";car.torque="310 Nm";car.drivetrain="RWD";car.transmission="6-speed manual"
        car.odometerMeters=42_500_000;car.privateNotes="Synthetic garage fixture"
        car.specifications=[VehicleSpecification(name:"Wheels",value:"18 inch")]
        var second=Vehicle();second.nickname="Weekender";second.make="Juniper";second.model="Touring";second.kind="Wagon";second.color="Sage"
        guard app.saveVehicle(car),app.saveVehicle(second) else{return}
        var service=MaintenanceEntry();service.title="Oil and filter";service.date=Date().addingTimeInterval(-86400*8)
        service.odometerMeters=42_200_000;service.notes="Synthetic service entry."
        _=app.saveMaintenance(service,for:car.id)
        for (index,distance) in [12_500.0,18_400,38_600].enumerated(){
            let started=Date().addingTimeInterval(-86400*Double(index+1));let ended=started.addingTimeInterval(2400)
            var drive=Drive(vehicleID:car.id,vehicleName:car.name,started:started,checkpoint:ended)
            drive.state = .finished;drive.ended=ended;drive.seconds=2400;drive.moving=1900
            drive.distance=distance;drive.title="Fixture outing \(index+1)"
            app.edit(drive)
        }
    }
}
#endif

