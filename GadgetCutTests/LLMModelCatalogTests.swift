import XCTest
@testable import GadgetCut

final class LLMModelCatalogTests: XCTestCase {
    func testModelsURLAppendsToVersionedBase() {
        XCTAssertEqual(
            LLMModelCatalog.modelsURL(baseURL: "http://192.168.190.208:8791/v1")?.absoluteString,
            "http://192.168.190.208:8791/v1/models"
        )
        XCTAssertEqual(
            LLMModelCatalog.modelsURL(baseURL: "http://192.168.190.208:8791/v1/")?.absoluteString,
            "http://192.168.190.208:8791/v1/models"
        )
    }

    func testModelsURLStripsChatCompletionsAndKeepsModels() {
        XCTAssertEqual(
            LLMModelCatalog.modelsURL(baseURL: "https://api.example.com/v1/chat/completions")?.absoluteString,
            "https://api.example.com/v1/models"
        )
        XCTAssertEqual(
            LLMModelCatalog.modelsURL(baseURL: "https://api.example.com/v1/models")?.absoluteString,
            "https://api.example.com/v1/models"
        )
    }

    func testModelsURLRejectsMissingSchemeOrHost() {
        XCTAssertNil(LLMModelCatalog.modelsURL(baseURL: ""))
        XCTAssertNil(LLMModelCatalog.modelsURL(baseURL: "not a url"))
    }

    func testParseOpenAIShapeSortsAndDeduplicates() throws {
        let json = """
        {"object":"list","data":[
            {"id":"glm-5.3-flash-free","object":"model"},
            {"id":"big-pickle","object":"model"},
            {"id":"glm-5.3-flash-free","object":"model"}
        ]}
        """.data(using: .utf8)!
        XCTAssertEqual(try LLMModelCatalog.parse(json), ["big-pickle", "glm-5.3-flash-free"])
    }

    func testParseOllamaShape() throws {
        let json = """
        {"models":[{"name":"qwen3:8b"},{"name":"llama3.2:latest"}]}
        """.data(using: .utf8)!
        XCTAssertEqual(try LLMModelCatalog.parse(json), ["llama3.2:latest", "qwen3:8b"])
    }

    func testParseRejectsPayloadWithoutModels() {
        XCTAssertThrowsError(try LLMModelCatalog.parse(Data("{}".utf8)))
        XCTAssertThrowsError(try LLMModelCatalog.parse(Data("not json".utf8)))
    }
}
