import SubsflowCore
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Asks where to save an export as soon as `export` is set, and clears it again.
    /// - Parameter problem: what went wrong with the last export, if anything did.
    func csvExporter(_ export: Binding<Export?>, problem: Binding<String?>) -> some View {
        modifier(CSVExporter(export: export, problem: problem))
    }
}

private struct CSVExporter: ViewModifier {
    @Binding var export: Export?
    @Binding var problem: String?
    @Environment(Library.self) private var library
    @State private var file: CSVFile?
    @State private var name = ""
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .onChange(of: export) {
                guard let export else { return }
                self.export = nil
                problem = nil
                Task { await prepare(export) }
            }
            .fileExporter(isPresented: $isPresented, document: file, contentType: .commaSeparatedText, defaultFilename: name) {
                if case .failure(let error) = $0 { problem = error.localizedDescription }
            }
    }

    private func prepare(_ export: Export) async {
        do {
            file = CSVFile(data: try await library.export(export))
            name = "Subsflow \(export == .items ? "items" : "charges") \(library.core.today)"
            isPresented = true
        } catch {
            problem = error.localizedDescription
        }
    }
}

nonisolated private struct CSVFile: FileDocument {
    static let readableContentTypes = [UTType.commaSeparatedText]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
