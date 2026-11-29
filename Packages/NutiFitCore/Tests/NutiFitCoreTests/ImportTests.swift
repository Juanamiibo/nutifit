import XCTest
@testable import NutiFitCore

/// Section 13.3 of the requirements: importing.
final class WebPageImportTests: XCTestCase {

    static let recipePage = """
    <!doctype html><html><head>
    <title>Lemon Chicken Traybake | Example Kitchen</title>
    <meta property="og:site_name" content="Example Kitchen">
    <meta property="og:description" content="A weeknight traybake.">
    <script type="application/ld+json">
    {"@context":"https://schema.org","@graph":[
      {"@type":"WebSite","name":"Example Kitchen"},
      {"@type":["Recipe","NewsArticle"],
       "name":"Lemon Chicken &amp; Potato Traybake",
       "description":"Juicy chicken with crispy potatoes.",
       "author":{"@type":"Person","name":"Ana López"},
       "prepTime":"PT15M","cookTime":"PT45M","totalTime":"PT1H",
       "recipeYield":["4","4 servings"],
       "recipeCategory":"Dinner",
       "recipeIngredient":["600 g chicken thighs","800 g potatoes, cubed","2 tbsp olive oil","1 lemon","Salt to taste"],
       "recipeInstructions":[
         {"@type":"HowToSection","name":"Prep","itemListElement":[
            {"@type":"HowToStep","text":"Heat the oven to 200 °C."},
            {"@type":"HowToStep","text":"Toss the potatoes with oil."}]},
         {"@type":"HowToStep","text":"Add the chicken and roast for 45 minutes."}],
       "nutrition":{"@type":"NutritionInformation","calories":"520 kcal","proteinContent":"38 g","carbohydrateContent":"40 g","fatContent":"22 g"}
      }]}
    </script></head><body><h1>Lemon Chicken</h1></body></html>
    """

    func testSchemaOrgRecipeIsExtracted() throws {
        let url = try XCTUnwrap(URL(string: "https://www.example.com/recipes/lemon-chicken?utm_source=x"))
        let output = WebPageRecipeImporter.importPage(html: Self.recipePage, url: url)
        XCTAssertTrue(output.usedStructuredData)
        let draft = try XCTUnwrap(output.drafts.first)
        let content = draft.content
        XCTAssertEqual(content.title, "Lemon Chicken & Potato Traybake")
        XCTAssertEqual(content.summary, "Juicy chicken with crispy potatoes.")
        XCTAssertEqual(content.servings, 4)
        XCTAssertEqual(content.prepMinutes, 60)
        XCTAssertEqual(content.ingredients.count, 5)
        XCTAssertEqual(content.ingredients[0].quantity, 600)
        XCTAssertEqual(content.ingredients[0].unit, .gram)
        XCTAssertEqual(content.ingredients[2].unit, .tablespoon)
        XCTAssertEqual(content.steps.count, 3)
        XCTAssertEqual(content.steps.last, "Add the chicken and roast for 45 minutes.")
        XCTAssertEqual(content.source.platform, .website)
        XCTAssertEqual(content.source.author, "Ana López")
        XCTAssertEqual(content.source.name, "Example Kitchen")
        XCTAssertTrue(content.categories.contains(.dinners))
        // Source nutrition is offered, never applied automatically.
        XCTAssertEqual(draft.sourceNutrition?.complete, Macros(energyKcal: 520, protein: 38, carbohydrates: 40, fat: 22))
        XCTAssertFalse(content.nutritionMode.isManual)
        // "Salt to taste" has no amount → flagged.
        XCTAssertTrue(draft.missingFields.contains(.quantities))
        XCTAssertFalse(draft.missingFields.contains(.servings))
    }

    func testCookidooPageGetsThermomixCategory() throws {
        let url = try XCTUnwrap(URL(string: "https://cookidoo.es/recipes/recipe/es-ES/r123456"))
        let html = Self.recipePage.replacingOccurrences(of: "\"recipeCategory\":\"Dinner\",", with: "")
        let output = WebPageRecipeImporter.importPage(html: html, url: url)
        XCTAssertEqual(output.drafts.first?.content.source.platform, .cookidoo)
        XCTAssertTrue(output.drafts.first?.content.categories.contains(.thermomix) ?? false)
    }

    func testCookidooLoginWallIsReportedNotBypassed() throws {
        let url = try XCTUnwrap(URL(string: "https://cookidoo.es/recipes/recipe/es-ES/r999"))
        let html = "<html><head><title>Cookidoo® – Sign in</title></head><body><form>Please log in</form></body></html>"
        let output = WebPageRecipeImporter.importPage(html: html, url: url)
        XCTAssertFalse(output.usedStructuredData)
        let draft = try XCTUnwrap(output.drafts.first)
        XCTAssertFalse(draft.hasRecipeData)
        XCTAssertTrue(draft.notices.first?.contains("Cookidoo") ?? false)
        XCTAssertEqual(draft.content.categories, [.thermomix])
        XCTAssertTrue(draft.missingFields.isSuperset(of: [.ingredients, .steps, .servings]))
    }

    func testPageWithoutStructuredDataFallsBackToText() throws {
        let html = """
        <html><head><title>Grandma's Lentil Soup</title></head><body>
        <h2>Ingredients</h2><ul><li>200 g lentils</li><li>1 onion</li><li>2 carrots</li></ul>
        <h2>Method</h2><ol><li>Chop the vegetables.</li><li>Simmer everything for 40 minutes.</li></ol>
        <p>Serves 4</p></body></html>
        """
        let output = WebPageRecipeImporter.importPage(html: html, url: URL(string: "https://blog.example.org/soup")!)
        XCTAssertFalse(output.usedStructuredData)
        let content = try XCTUnwrap(output.drafts.first?.content)
        XCTAssertEqual(content.title, "Grandma's Lentil Soup")
        XCTAssertEqual(content.ingredients.map(\.name), ["Lentils", "Onion", "Carrots"])
        XCTAssertEqual(content.steps.count, 2)
        XCTAssertEqual(content.servings, 4)
    }

    func testHTMLEntityDecoding() {
        XCTAssertEqual(HTMLUtilities.decodeEntities("Fish &amp; chips &frac12; &#233;t&#xE9;"), "Fish & chips ½ été")
    }
}

final class SocialImportTests: XCTestCase {

    func testPlatformDetection() {
        XCTAssertEqual(SourceLinkClassifier.platform(for: URL(string: "https://youtu.be/abc")!), .youtube)
        XCTAssertEqual(SourceLinkClassifier.platform(for: URL(string: "https://m.youtube.com/watch?v=abc")!), .youtube)
        XCTAssertEqual(SourceLinkClassifier.platform(for: URL(string: "https://www.instagram.com/reel/xyz/")!), .instagram)
        XCTAssertEqual(SourceLinkClassifier.platform(for: URL(string: "https://vm.tiktok.com/ZM123/")!), .tiktok)
        XCTAssertEqual(SourceLinkClassifier.platform(for: URL(string: "https://cookidoo.de/recipes/recipe/de-DE/r1")!), .cookidoo)
        XCTAssertEqual(SourceLinkClassifier.platform(for: URL(string: "https://notyoutube.com.example.org/x")!), .website)
    }

    func testURLFromPastedShareText() {
        let url = SourceLinkClassifier.url(from: "Look at this! https://www.tiktok.com/@chef/video/123 #food")
        XCTAssertEqual(url?.absoluteString, "https://www.tiktok.com/@chef/video/123")
        XCTAssertEqual(SourceLinkClassifier.url(from: "example.com/recipe")?.absoluteString, "https://example.com/recipe")
        XCTAssertNil(SourceLinkClassifier.url(from: "not a link"))
    }

    func testOfficialOEmbedEndpointsOnly() {
        XCTAssertTrue(SourceLinkClassifier.oEmbedURL(for: URL(string: "https://www.youtube.com/watch?v=abc")!)!.absoluteString.hasPrefix("https://www.youtube.com/oembed"))
        XCTAssertTrue(SourceLinkClassifier.oEmbedURL(for: URL(string: "https://www.tiktok.com/@a/video/1")!)!.absoluteString.hasPrefix("https://www.tiktok.com/oembed"))
        // Instagram oEmbed needs a Meta access token: not used.
        XCTAssertNil(SourceLinkClassifier.oEmbedURL(for: URL(string: "https://www.instagram.com/p/xyz/")!))
    }

    func testTikTokCaptionFromOEmbed() throws {
        let json = """
        {"version":"1.0","type":"video","title":"High protein overnight oats 🥣\\n- 50 g rolled oats\\n- 150 g greek yogurt\\n- 100 ml milk\\n- 1 tsp honey\\nMix and leave overnight. #mealprep #protein","author_name":"Chef Test","provider_name":"TikTok"}
        """
        let oEmbed = try XCTUnwrap(OEmbedResponse.decode(Data(json.utf8)))
        let input = SocialPostImporter.Input(url: URL(string: "https://www.tiktok.com/@chef/video/1")!, platform: .tiktok, oEmbed: oEmbed)
        let output = SocialPostImporter.importPost(input)
        XCTAssertFalse(output.isRestricted)
        let content = try XCTUnwrap(output.drafts.first?.content)
        XCTAssertEqual(content.title, "High protein overnight oats 🥣")
        XCTAssertEqual(content.ingredients.count, 4)
        XCTAssertEqual(content.ingredients[1].quantity, 150)
        XCTAssertEqual(content.source.author, "Chef Test")
        XCTAssertEqual(content.source.platform, .tiktok)
        XCTAssertTrue(output.drafts[0].missingFields.contains(.servings))
    }

    func testYouTubeDescriptionFromPageMetadata() throws {
        let html = """
        <html><head><meta property="og:title" content="5-minute omelette">
        <meta property="og:description" content="Ingredients: 3 eggs, 20 g butter.
        3 eggs
        20 g butter
        Salt to taste"></head></html>
        """
        let oEmbed = OEmbedResponse(title: "5-minute omelette", authorName: "Cooking Channel", authorURL: nil, providerName: "YouTube")
        let output = SocialPostImporter.importPost(.init(url: URL(string: "https://www.youtube.com/watch?v=abc")!, platform: .youtube, oEmbed: oEmbed, html: html))
        let draft = try XCTUnwrap(output.drafts.first)
        XCTAssertFalse(output.isRestricted)
        XCTAssertEqual(draft.content.title, "5-minute omelette")
        XCTAssertTrue(draft.content.ingredients.contains { $0.name == "Butter" && $0.quantity == 20 })
        XCTAssertTrue(draft.notices.contains { $0.contains("shortened") })
    }

    func testInstagramWithoutAccessIsRestrictedAndOffersManualEntry() throws {
        let loginWall = "<html><head><title>Instagram</title><meta property=\"og:title\" content=\"Instagram\"></head><body>Log in</body></html>"
        let output = SocialPostImporter.importPost(.init(url: URL(string: "https://www.instagram.com/p/xyz/")!, platform: .instagram, html: loginWall))
        XCTAssertTrue(output.isRestricted)
        XCTAssertTrue(output.notices.first?.contains("Paste Text") ?? false)
        XCTAssertEqual(output.drafts.count, 1)
        XCTAssertFalse(output.drafts[0].hasRecipeData)
        XCTAssertEqual(output.drafts[0].content.source.url, "https://www.instagram.com/p/xyz/")
    }
}

final class TextAndDocumentImportTests: XCTestCase {

    static let twoRecipes = """
    Family Recipes

    Banana Oat Pancakes
    Serves 2
    Prep time: 15 min
    Ingredients
    2 bananas
    100 g rolled oats
    2 eggs
    150 ml whole milk
    Method
    1. Blend everything until smooth.
    2. Cook spoonfuls in a hot pan for 2 minutes per side.

    Tortilla de patatas
    Para 4 personas
    Tiempo total: 45 minutos
    Ingredientes
    600 g de patatas
    6 huevos
    1 cebolla
    100 ml de aceite de oliva
    Sal al gusto
    Preparación
    1. Pelar y cortar las patatas y la cebolla.
    2. Freír a fuego lento y mezclar con el huevo batido.
    3. Cuajar la tortilla por ambos lados.
    """

    /// The same two recipes as a real .docx, written by .NET's ZipArchive (Deflate).
    static let twoRecipesDOCXBase64 = "UEsDBBQAAAAIAOybfV15bjPX6AAAAK0BAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbH1QyU7DMBD9FWuuKHHggBCK0wPLETiUDxjZk8SqN3nc0v49Tlt6QIXjzFv1+tXeO7GjzDYGBbdtB4KCjsaGScHn+rV5AMEFg0EXAyk4EMNq6NeHRCyqNrCCuZT0KCXrmTxyGxOFiowxeyz1zJNMqDc4kbzrunupYygUSlMWDxj6Zxpx64p42df3qUcmxyCeTsQlSwGm5KzGUnG5C+ZXSnNOaKvyyOHZJr6pBJBXExbk74Cz7r0Ok60h8YG5vKGvLPkVs5Em6q2vyvZ/mys94zhaTRf94pZy1MRcF/euvSAebfjpL49zD99QSwMEFAAAAAgA7Jt9XZv9N+qtAAAAKQEAAAsAAABfcmVscy8ucmVsc43POw7CMAwG4KtE3mlaBoRQ0y4IqSsqB7ASN61oHkrCo7cnAwNFDIy2f3+W6/ZpZnanECdnBVRFCYysdGqyWsClP232wGJCq3B2lgQsFKFt6jPNmPJKHCcfWTZsFDCm5A+cRzmSwVg4TzZPBhcMplwGzT3KK2ri27Lc8fBpwNpknRIQOlUB6xdP/9huGCZJRydvhmz6ceIrkWUMmpKAhwuKq3e7yCzwpuarF5sXUEsDBBQAAAAIAOybfV1qohT5RwIAAKwQAAARAAAAd29yZC9kb2N1bWVudC54bWzNmMFu3CAQhl9l5HvW3m0SVVZ2I6VSqh7arpr0AWZh1qYBBgHe7fadeuoj5MU6tjfJpfciW4ANhs8MzD/i5vans3CgmAz7dbVcNBWQV6yN79bV98f7i/cVpIxeo2VP6+pEqbrd3BxbzWpw5DNIBz61x3XV5xzauk6qJ4dpwYG81O05OszyGLv6yFGHyIpSkv6drVdNc107NL4au9yxPo15mJJtnLKHfLIEx/aAdl19GTuzVb25qV9bzMlctui7l7bkLz7enZueqyfYNgVU8ichUqJ4oGpzj87YE3wjZQKlsX2ev5qH+R9IRUDcoZcLvmKGLXqFT4VMzsOYJVgVAbONFCAbRy0sr8AZXwTVJ99F0kb2ZxkmW8FuWkxl0CybBjqIbC1pYCxmjqjrykBZXjUgunDsWUYS5/hUBNVnyj3rIlCWC7iz5DWQaOcp9yJnMPhsLCTHnPtFEZSrBXxgfoIUmP1+sAmMB4SeMwT0INIMq9FlDVncaaAIyWgqA70IiEeOYlKLoEkmLMtVxvbcYkS4HC2WuBSf+mjIBYbMGW0Ll1fzuuIy4N7ksJAQ5npSoMKW1TX0Ax0KMdkSFO1EobEMmmYSRDGYVJhMY4mtOZRB94AW5O6GlLkIoDEoFh+lzPOfMuJh0estWYxwAiVOXQoW08vmk5fi48/LrQz5E+W+j/T8O4pc7wfqGCTayCykjn6p8UcUeyA771gJrrPRXAb6Owk6BvwxTbHIwVlBg8Qa6Hac5K3m9G/URCpv4zzIfBhQvx00bP4CUEsBAhQAFAAAAAgA7Jt9XXluM9foAAAArQEAABMAAAAAAAAAAAAAAAAAAAAAAFtDb250ZW50X1R5cGVzXS54bWxQSwECFAAUAAAACADsm31dm/036q0AAAApAQAACwAAAAAAAAAAAAAAAAAZAQAAX3JlbHMvLnJlbHNQSwECFAAUAAAACADsm31daqIU+UcCAACsEAAAEQAAAAAAAAAAAAAAAADvAQAAd29yZC9kb2N1bWVudC54bWxQSwUGAAAAAAMAAwC5AAAAZQQAAAAA"

    private func assertTwoRecipes(_ drafts: [RecipeDraft], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(drafts.count, 2, "A document with two recipes must offer both", file: file, line: line)
        guard drafts.count == 2 else { return }
        let pancakes = drafts[0].content
        XCTAssertEqual(pancakes.title, "Banana Oat Pancakes", file: file, line: line)
        XCTAssertEqual(pancakes.servings, 2, file: file, line: line)
        XCTAssertEqual(pancakes.prepMinutes, 15, file: file, line: line)
        XCTAssertEqual(pancakes.ingredients.count, 4, file: file, line: line)
        XCTAssertEqual(pancakes.steps.count, 2, file: file, line: line)

        let tortilla = drafts[1].content
        XCTAssertEqual(tortilla.title, "Tortilla de patatas", file: file, line: line)
        XCTAssertEqual(tortilla.servings, 4, file: file, line: line)
        XCTAssertEqual(tortilla.prepMinutes, 45, file: file, line: line)
        XCTAssertEqual(tortilla.ingredients.count, 5, file: file, line: line)
        XCTAssertEqual(tortilla.ingredients[0].unit, .gram, file: file, line: line)
        XCTAssertEqual(tortilla.ingredients[0].name, "Patatas", file: file, line: line)
        XCTAssertNil(tortilla.ingredients[4].quantity, "Sal al gusto has no amount", file: file, line: line)
        XCTAssertEqual(tortilla.steps.count, 3, file: file, line: line)
    }

    func testTXTWithTwoRecipes() throws {
        let data = Data(Self.twoRecipes.utf8)
        let text = try DocumentTextExtractor.text(fromPlainText: data)
        let drafts = PlainTextRecipeParser().parse(text, source: RecipeSource(platform: .document, name: "recipes.txt"))
        assertTwoRecipes(drafts)
    }

    func testTXTInWindows1252Encoding() throws {
        let latin = try XCTUnwrap(Self.twoRecipes.data(using: .windowsCP1252))
        let text = try DocumentTextExtractor.text(fromPlainText: latin)
        XCTAssertTrue(text.contains("Preparación"))
    }

    func testDOCXWithTwoRecipes() throws {
        let data = try XCTUnwrap(Data(base64Encoded: Self.twoRecipesDOCXBase64))
        let text = try DocumentTextExtractor.text(fromDOCX: data)
        XCTAssertTrue(text.contains("Preparación"))
        let drafts = PlainTextRecipeParser().parse(text, source: RecipeSource(platform: .document, name: "recipes.docx"))
        assertTwoRecipes(drafts)
    }

    func testInvalidDOCXIsRejected() {
        XCTAssertThrowsError(try DocumentTextExtractor.text(fromDOCX: Data("not a zip".utf8))) { error in
            XCTAssertEqual(error as? DocumentExtractionError, .notADocx)
        }
    }

    func testThermomixTextIsCategorised() {
        let text = """
        Crema de calabacín (Thermomix)
        Ingredientes
        500 g de calabacín
        1 cebolla
        Preparación
        1. Trocear 5 seg/vel 5.
        2. Programar 20 min/100°C/vel 1.
        """
        let drafts = PlainTextRecipeParser().parse(text, source: RecipeSource(platform: .document))
        XCTAssertEqual(drafts.count, 1)
        XCTAssertTrue(drafts[0].content.categories.contains(.thermomix))
        XCTAssertEqual(drafts[0].content.title, "Crema de calabacín (Thermomix)")
    }

    func testIncompleteImportFlagsMissingFields() {
        let drafts = PlainTextRecipeParser().parse("Mystery Stew\nIngredients\n2 carrots\nSome dragon fruit", source: RecipeSource(platform: .pastedText))
        let missing = drafts.first?.missingFields ?? []
        XCTAssertTrue(missing.isSuperset(of: [.steps, .servings, .prepTime, .quantities]))
        XCTAssertFalse(missing.contains(.title))
    }

    func testUnknownIngredientsStayUnlinked() {
        let drafts = PlainTextRecipeParser().parse("Odd Dish\nIngredients\n100 g zorblax root", source: RecipeSource(platform: .pastedText))
        let ingredient = drafts.first?.content.ingredients.first
        XCTAssertNotNil(ingredient)
        XCTAssertNil(ingredient?.food, "Importers never link foods on their own")
        XCTAssertEqual(FoodCatalog.bundled.resolve(ingredient?.name ?? ""), .notFound)
        let nutrition = NutritionEngine.calculate(drafts[0].content)
        XCTAssertEqual(nutrition.status, .partial)
    }
}

final class InflateTests: XCTestCase {
    func testStoredBlock() throws {
        // BFINAL=1, BTYPE=00, LEN=5, NLEN=~5, "hello"
        let stored: [UInt8] = [0x01, 0x05, 0x00, 0xFA, 0xFF] + Array("hello".utf8)
        XCTAssertEqual(try Inflate.decompress(stored), Array("hello".utf8))
    }

    func testFixedHuffmanBlock() throws {
        // "hello hello hello" as raw DEFLATE from .NET's DeflateStream (fixed Huffman + back-reference).
        let compressed: [UInt8] = [0xCB, 0x48, 0xCD, 0xC9, 0xC9, 0x57, 0xC8, 0x40, 0x90, 0x00]
        XCTAssertEqual(String(decoding: try Inflate.decompress(compressed), as: UTF8.self), "hello hello hello")
    }

    func testTruncatedInputThrows() {
        XCTAssertThrowsError(try Inflate.decompress([0xCB, 0x48]))
    }
}
