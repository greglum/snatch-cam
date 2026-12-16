import Foundation
import Testing
@testable import SnatchCore

struct TranscriptionResponseTests {
    @Test func missingTextInHTTP200Throws() async throws {
        let wav = try shortWav()
        let transcriber = OpenAICompatibleTranscriber(
            name: "custom", baseURL: "http://localhost:8000/v1", key: nil, model: "whisper-1", chunkSeconds: 600
        )
        let transport: HTTP.Transport = { req, _ in
            (Data(#"{"error":{"message":"model unavailable"}}"#.utf8), response(req, 200))
        }
        try await HTTP.$transport.withValue(transport) {
            let err = await #expect(throws: SnatchError.self) {
                try await transcriber.transcribe(wav, language: "en")
            }
            if let err {
                #expect("\(err)".contains("custom"))
                #expect(!"\(err)".contains("model unavailable"))
            }
        }
    }

    @Test func explicitEmptyTextInHTTP200Succeeds() async throws {
        let wav = try shortWav()
        let transcriber = OpenAICompatibleTranscriber(
            name: "custom", baseURL: "http://localhost:8000/v1", key: nil, model: "whisper-1", chunkSeconds: 600
        )
        let transport: HTTP.Transport = { req, _ in
            (Data(#"{"text":""}"#.utf8), response(req, 200))
        }
        let transcript = try await HTTP.$transport.withValue(transport) {
            try await transcriber.transcribe(wav, language: "en")
        }
        #expect(transcript.text == "")
        #expect(transcript.words.isEmpty)
    }
}
