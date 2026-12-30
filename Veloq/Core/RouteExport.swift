import Foundation

enum RouteExport {
    static func csv(_ points: [TrackPoint]) -> String {
        let date = formatter()
        var rows = ["time_utc,segment,latitude,longitude,horizontal_accuracy_m,speed_m_s,speed_source,altitude_m,course_deg,acceleration_m_s2,lateral_g"]
        for p in points {
            let position = [date.string(from: p.time), String(p.segment), String(p.latitude), String(p.longitude), String(p.accuracy)]
            let optional = [p.altitude,p.course,p.acceleration,p.lateralG].map { $0.map { String($0) } ?? "" }
            rows.append((position + [p.speed.map { String($0) } ?? "", p.source?.rawValue ?? ""] + optional).joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }
    static func gpx(_ points: [TrackPoint]) -> String {
        let date = formatter()
        var xml = #"<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1" creator="Veloq" xmlns="http://www.topografix.com/GPX/1/1"><trk>"#
        var segment: Int?
        for p in points {
            if p.segment != segment { if segment != nil { xml += "</trkseg>" }; xml += "<trkseg>"; segment = p.segment }
            xml += "<trkpt lat=\"\(p.latitude)\" lon=\"\(p.longitude)\">"
            if let h = p.altitude { xml += "<ele>\(h)</ele>" }
            xml += "<time>\(date.string(from: p.time))</time></trkpt>"
        }
        if segment != nil { xml += "</trkseg>" }
        return xml + "</trk></gpx>"
    }
    private static func formatter() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return f
    }
}

