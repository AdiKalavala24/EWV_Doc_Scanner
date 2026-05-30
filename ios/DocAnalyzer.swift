import PDFKit
import UIKit
import Vision

/*Vision Framework has a unique architecture. the program first creates a request to
use the pretrained apple models on the hardware. then the request is sent to a handler,
and you get an observation (your output) which gives a confidence score of what is going on in the input data

(Ex. if you are analyzing a page, the observation will say it is 99% sure the text  says 'so and so')

*/
class DocAnalyzer {

    private var textRequest: VNRecognizeTextRequest!

    //initializes the request
    init() {
        textRequest = VNRecognizeTextRequest(completionHandler: self.handleRecognizeTextRequest)

        textRequest.recognitionLevel = .accurate
    }

    func processPDF(at fileURL: URL) {

        guard let document = PDFDocument(url: fileURL) else {

            print("Failed to load PDF.")
            return
        }

        for pageIndex in 0..<document.pageCount {

            guard let page = document.page(at: pageIndex) else { continue }

            let pageSize = page.bounds(for: .mediaBox).size
            let uiImage = page.thumbnail(of: pageSize, for: .mediaBox)

            guard let cgImage = uiImage.cgImage else { continue }

            setupVision(image: cgImage)

        }

    }

    private func setupVision(image: CGImage) {
        let imageRequestHandler = VNImageRequestHandler(cgImage: image, options: [:])

        do {
            try imageRequestHandler.perform([textRequest])
        } catch {
            print("failed to analyze image: \(error)")
        }

    }

    private func handleRecognizeTextRequest(request: VNRequest?, error: Error?) {

        if let error = error {
            print("Vision Error: \(error)")
            return
        }

        guard let observations = request.results as? [VNRecognizedTextObservation] else { return }

        for observation in observations {

            if let topCandidate = observation.topCandidates(1).first {

                print(topCandidate.string)
            }
        }

    }

}
