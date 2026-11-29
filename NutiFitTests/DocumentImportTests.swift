import XCTest
import UIKit
@testable import NutiFit

/// Requirement 13.3: TXT, PDF and DOCX import through the app's real service
/// (file access, PDFKit text extraction, parsing and unambiguous food linking).
@MainActor
final class DocumentImportTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "NutiFitImportTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private let recipeText = """
    Lentil Soup
    Serves 4
    Ingredients
    200 g lentils
    1 onion
    2 tbsp olive oil
    Salt to taste
    Method
    1. Chop the onion.
    2. Simmer everything for 40 minutes.
    """

    func testTXTImport() throws {
        let url = directory.appending(path: "soup.txt")
        try recipeText.write(to: url, atomically: true, encoding: .utf8)
        let result = try RecipeImportService().importDocument(at: url)
        let draft = try XCTUnwrap(result.drafts.first)
        XCTAssertEqual(draft.content.title, "Lentil Soup")
        XCTAssertEqual(draft.content.servings, 4)
        XCTAssertEqual(draft.content.ingredients.count, 4)
        XCTAssertEqual(draft.content.source.platform, .document)
        XCTAssertEqual(draft.content.source.name, "soup.txt")
        // Unambiguous foods are pre-linked; "lentils" (uncooked vs boiled) is left for the user.
        XCTAssertEqual(draft.content.ingredients.first { $0.name == "Olive oil" }?.food?.id, "olive-oil")
        XCTAssertNil(draft.content.ingredients.first { $0.name == "Lentils" }?.food)
        XCTAssertTrue(draft.content.ingredients.first { $0.name == "Salt" }?.isExcluded ?? false)
    }

    func testPDFImportUsesTextLayer() throws {
        let url = directory.appending(path: "soup.pdf")
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        try renderer.writePDF(to: url) { context in
            context.beginPage()
            (recipeText as NSString).draw(in: CGRect(x: 40, y: 40, width: 532, height: 700),
                                          withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
        }
        let result = try RecipeImportService().importDocument(at: url)
        let draft = try XCTUnwrap(result.drafts.first)
        XCTAssertEqual(draft.content.title, "Lentil Soup")
        XCTAssertEqual(draft.content.ingredients.count, 4)
        XCTAssertEqual(draft.content.steps.count, 2)
    }

    func testPDFWithoutTextIsReported() throws {
        let url = directory.appending(path: "scan.pdf")
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 200, height: 200))
        try renderer.writePDF(to: url) { context in
            context.beginPage()
            UIColor.gray.setFill()
            context.fill(CGRect(x: 20, y: 20, width: 100, height: 100))
        }
        XCTAssertThrowsError(try RecipeImportService().importDocument(at: url)) { error in
            guard case .importFailed? = error as? AppError else { return XCTFail("Unexpected error \(error)") }
        }
    }

    func testDOCXImportWithTwoRecipesOffersBoth() throws {
        // Same fixture as NutiFitCoreTests (a real deflate-compressed .docx).
        let base64 = "UEsDBBQAAAAIAOybfV15bjPX6AAAAK0BAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbH1QyU7DMBD9FWuuKHHggBCK0wPLETiUDxjZk8SqN3nc0v49Tlt6QIXjzFv1+tXeO7GjzDYGBbdtB4KCjsaGScHn+rV5AMEFg0EXAyk4EMNq6NeHRCyqNrCCuZT0KCXrmTxyGxOFiowxeyz1zJNMqDc4kbzrunupYygUSlMWDxj6Zxpx64p42df3qUcmxyCeTsQlSwGm5KzGUnG5C+ZXSnNOaKvyyOHZJr6pBJBXExbk74Cz7r0Ok60h8YG5vKGvLPkVs5Em6q2vyvZ/mys94zhaTRf94pZy1MRcF/euvSAebfjpL49zD99QSwMEFAAAAAgA7Jt9XZv9N+qtAAAAKQEAAAsAAABfcmVscy8ucmVsc43POw7CMAwG4KtE3mlaBoRQ0y4IqSsqB7ASN61oHkrCo7cnAwNFDIy2f3+W6/ZpZnanECdnBVRFCYysdGqyWsClP232wGJCq3B2lgQsFKFt6jPNmPJKHCcfWTZsFDCm5A+cRzmSwVg4TzZPBhcMplwGzT3KK2ri27Lc8fBpwNpknRIQOlUB6xdP/9huGCZJRydvhmz6ceIrkWUMmpKAhwuKq3e7yCzwpuarF5sXUEsDBBQAAAAIAOybfV1qohT5RwIAAKwQAAARAAAAd29yZC9kb2N1bWVudC54bWzNmMFu3CAQhl9l5HvW3m0SVVZ2I6VSqh7arpr0AWZh1qYBBgHe7fadeuoj5MU6tjfJpfciW4ANhs8MzD/i5vans3CgmAz7dbVcNBWQV6yN79bV98f7i/cVpIxeo2VP6+pEqbrd3BxbzWpw5DNIBz61x3XV5xzauk6qJ4dpwYG81O05OszyGLv6yFGHyIpSkv6drVdNc107NL4au9yxPo15mJJtnLKHfLIEx/aAdl19GTuzVb25qV9bzMlctui7l7bkLz7enZueqyfYNgVU8ichUqJ4oGpzj87YE3wjZQKlsX2ev5qH+R9IRUDcoZcLvmKGLXqFT4VMzsOYJVgVAbONFCAbRy0sr8AZXwTVJ99F0kb2ZxkmW8FuWkxl0CybBjqIbC1pYCxmjqjrykBZXjUgunDsWUYS5/hUBNVnyj3rIlCWC7iz5DWQaOcp9yJnMPhsLCTHnPtFEZSrBXxgfoIUmP1+sAmMB4SeMwT0INIMq9FlDVncaaAIyWgqA70IiEeOYlKLoEkmLMtVxvbcYkS4HC2WuBSf+mjIBYbMGW0Ll1fzuuIy4N7ksJAQ5npSoMKW1TX0Ax0KMdkSFO1EobEMmmYSRDGYVJhMY4mtOZRB94AW5O6GlLkIoDEoFh+lzPOfMuJh0estWYxwAiVOXQoW08vmk5fi48/LrQz5E+W+j/T8O4pc7wfqGCTayCykjn6p8UcUeyA771gJrrPRXAb6Owk6BvwxTbHIwVlBg8Qa6Hac5K3m9G/URCpv4zzIfBhQvx00bP4CUEsBAhQAFAAAAAgA7Jt9XXluM9foAAAArQEAABMAAAAAAAAAAAAAAAAAAAAAAFtDb250ZW50X1R5cGVzXS54bWxQSwECFAAUAAAACADsm31dm/036q0AAAApAQAACwAAAAAAAAAAAAAAAAAZAQAAX3JlbHMvLnJlbHNQSwECFAAUAAAACADsm31daqIU+UcCAACsEAAAEQAAAAAAAAAAAAAAAADvAQAAd29yZC9kb2N1bWVudC54bWxQSwUGAAAAAAMAAwC5AAAAZQQAAAAA"
        let url = directory.appending(path: "recipes.docx")
        try XCTUnwrap(Data(base64Encoded: base64)).write(to: url)
        let result = try RecipeImportService().importDocument(at: url)
        XCTAssertEqual(result.drafts.map(\.content.title), ["Banana Oat Pancakes", "Tortilla de patatas"])
        XCTAssertTrue(result.notices.contains { $0.contains("2 recipes") })
    }

    func testUnsupportedFileIsRejected() throws {
        let url = directory.appending(path: "photo.png")
        try Data([0x89, 0x50]).write(to: url)
        XCTAssertThrowsError(try RecipeImportService().importDocument(at: url))
    }

    func testPastedTextWithoutRecipeKeepsTextForManualCompletion() {
        let result = RecipeImportService().importText("Just a nice photo of my lunch today!")
        XCTAssertEqual(result.drafts.count, 1)
        XCTAssertFalse(result.drafts[0].hasRecipeData)
        XCTAssertEqual(result.drafts[0].content.summary, "Just a nice photo of my lunch today!")
        XCTAssertFalse(result.notices.isEmpty)
    }
}
