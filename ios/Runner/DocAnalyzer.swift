import PDFKit
import UIKit
import Vision

/// Runs Apple Vision text recognition on a PDF or image file.
/// Vision uses the Apple Neural Engine on supported hardware automatically
/// (CPU/GPU fallback on simulator and older devices).
final class DocAnalyzer {

    enum AnalyzerError: Error {
        case unreadableFile(String)
        case noPages
    }

    func scan(fileURL: URL, completion: @escaping (Result<[String], Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let images = try self.rasterize(fileURL: fileURL)
                guard !images.isEmpty else { throw AnalyzerError.noPages }

                var lines: [String] = []
                for cgImage in images {
                    lines.append(contentsOf: try self.recognizeText(in: cgImage))
                }
                completion(.success(lines))
            } catch {
                completion(.failure(error))
            }
        }
    }

    // MARK: - Rasterization

    private func rasterize(fileURL: URL) throws -> [CGImage] {
        let ext = fileURL.pathExtension.lowercased()
        if ext == "pdf" {
            return try rasterizePDF(at: fileURL)
        }
        guard let uiImage = UIImage(contentsOfFile: fileURL.path),
              let cg = uiImage.cgImage
        else {
            throw AnalyzerError.unreadableFile(fileURL.lastPathComponent)
        }
        return [cg]
    }

    private func rasterizePDF(at fileURL: URL) throws -> [CGImage] {
    guard let document = PDFDocument(url: fileURL) else {
        throw AnalyzerError.unreadableFile(fileURL.lastPathComponent)
    }
    let scale: CGFloat = 3
    var images: [CGImage] = []
    for index in 0..<document.pageCount {
        guard let page = document.page(at: index) else { continue }
        let pointSize = page.bounds(for: .mediaBox).size
        let pixelSize = CGSize(width: pointSize.width * scale,
                               height: pointSize.height * scale)
        let thumb = page.thumbnail(of: pixelSize, for: .mediaBox)
        if let cg = thumb.cgImage { images.append(cg) }
    }
    return images
}

    // MARK: - Vision

    private func recognizeText(in image: CGImage) throws -> [String] {
        var output: [String] = []
        let request = VNRecognizeTextRequest { req, _ in
            guard let observations = req.results as? [VNRecognizedTextObservation] else { return }
            for obs in observations {
                if let top = obs.topCandidates(1).first {
                    output.append(top.string)
                }
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        return output
    }
}
