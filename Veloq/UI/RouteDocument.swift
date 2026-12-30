import SwiftUI
import UniformTypeIdentifiers

struct RouteDocument: FileDocument {
    var text = ""
    var ext = "csv"
    var type: UTType { ext == "csv" ? .commaSeparatedText : UTType(filenameExtension: "gpx") ?? .xml }
    static var readableContentTypes: [UTType] { [.commaSeparatedText, UTType(filenameExtension: "gpx") ?? .xml] }
    init(text: String = "", ext: String = "csv") { self.text = text; self.ext = ext }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, let value = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        text = value; ext = configuration.contentType == .commaSeparatedText ? "csv" : "gpx"
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}

