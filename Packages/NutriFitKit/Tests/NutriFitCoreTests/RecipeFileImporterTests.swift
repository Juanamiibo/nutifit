import Foundation
import Testing
@testable import NutriFitCore

/// Files written by the NutriFit Recipe Builder (tools/recipe-builder). The two
/// samples below were produced by the Python program itself, unchanged.
enum RecipeBuilderSamples {
    static let complete = """
    {
      "format": "nutrifit-recipe",
      "formatVersion": 1,
      "id": 1,
      "uuid": "0FB6F613-0F82-4C0D-8D5C-C7B830455A1A",
      "name": "Pollo al curry",
      "description": "Suave y rápido.",
      "category": "lunch",
      "tags": [
        "Cena",
        "rápida",
        "sin gluten"
      ],
      "sourceUrl": "https://cookidoo.es/recipes/recipe/es-ES/r123",
      "sourcePlatform": "Cookidoo",
      "servings": 4,
      "prepMinutes": 10,
      "cookMinutes": 25,
      "ingredients": [
        {
          "text": "400 g de pechuga de pollo",
          "quantity": 400,
          "unit": "g",
          "name": "pechuga de pollo"
        },
        {
          "text": "1 cebolla",
          "quantity": 1,
          "unit": null,
          "name": "cebolla"
        },
        {
          "text": "200 ml leche de coco",
          "quantity": 200,
          "unit": "ml",
          "name": "leche de coco"
        },
        {
          "text": "1 1/2 cucharadita de curry",
          "quantity": 1.5,
          "unit": "tsp",
          "name": "curry"
        },
        {
          "text": "sal al gusto",
          "quantity": null,
          "unit": null,
          "name": "sal al gusto"
        }
      ],
      "instructions": [
        "Trocea la cebolla.",
        "Sofríe 5 min.",
        "Añade el resto y cocina 20 min."
      ],
      "nutrition": {
        "basis": "perServing",
        "kcal": 450,
        "protein": 35.5,
        "carbohydrates": 12,
        "fat": 28
      },
      "thermomix": true,
      "image": "images/0001-pollo-al-curry.jpg",
      "imageIsPlaceholder": false,
      "createdAt": "2026-12-08T21:31:56Z",
      "updatedAt": "2026-12-08T21:31:56Z"
    }
    """

    static let partial = """
    {
      "format": "nutrifit-recipe",
      "formatVersion": 1,
      "id": 2,
      "uuid": "8B51CC81-1602-42BA-85B0-C68B3EA6C493",
      "name": "Tostadas de aguacate",
      "description": "",
      "category": "breakfast",
      "tags": [],
      "sourceUrl": "",
      "sourcePlatform": "Instagram",
      "servings": 2,
      "prepMinutes": null,
      "cookMinutes": null,
      "ingredients": [
        {
          "text": "2 rebanadas de pan",
          "quantity": 2,
          "unit": "slice",
          "name": "pan"
        },
        {
          "text": "1 aguacate",
          "quantity": 1,
          "unit": null,
          "name": "aguacate"
        }
      ],
      "instructions": [
        "Tuesta el pan y añade el aguacate."
      ],
      "nutrition": {
        "basis": "wholeRecipe",
        "kcal": 320,
        "protein": null,
        "carbohydrates": null,
        "fat": 9
      },
      "thermomix": false,
      "image": "images/placeholder.png",
      "imageIsPlaceholder": true,
      "createdAt": "2026-12-08T21:31:56Z",
      "updatedAt": "2026-12-08T21:31:56Z"
    }
    """

    /// The complete sample with some fields replaced (JSON fragments).
    static func complete(replacing changes: [String: String]) -> Data {
        var text = complete
        for (old, new) in changes {
            text = text.replacingOccurrences(of: old, with: new)
        }
        return Data(text.utf8)
    }
}

@Suite("Recipe Builder files")
struct RecipeFileImporterTests {
    @Test func everyFieldOfACompleteFile() throws {
        let result = try RecipeFileImporter.parse(Data(RecipeBuilderSamples.complete.utf8))
        let draft = result.draft
        #expect(result.id == UUID(uuidString: "0FB6F613-0F82-4C0D-8D5C-C7B830455A1A"))
        #expect(result.number == 1)
        #expect(draft.title == "Pollo al curry")
        #expect(draft.summary == "Suave y rápido.")
        #expect(draft.meals == [.lunch, .dinner], "Category plus the tag «Cena»")
        #expect(draft.servings == 4)
        #expect(draft.prepMinutes == 35, "Preparation plus cooking")
        #expect(draft.prepMethod == .thermomix)
        #expect(draft.ingredients.map(\.text) == [
            "400 g pechuga de pollo", "1 cebolla", "200 ml leche de coco", "1.5 tsp curry", "sal al gusto"
        ])
        #expect(draft.instructions == "Trocea la cebolla.\nSofríe 5 min.\nAñade el resto y cocina 20 min.")
        #expect(draft.nutrition == RecipeNutrition(
            values: Nutrients(energyKcal: 450, protein: 35.5, carbohydrates: 12, fat: 28),
            basis: .perServing
        ))
        #expect(draft.source == "https://cookidoo.es/recipes/recipe/es-ES/r123")
        #expect(draft.notes == "Platform: Cookidoo\nTags: rápida, sin gluten\nPreparation 10 min · Cooking 25 min")
        #expect(draft.imageData == nil, "The image is read from its own file")
        #expect(result.imagePath == "images/0001-pollo-al-curry.jpg")
        #expect(result.missing.isEmpty)
    }

    @Test func partialNutritionIsNotUsedButKeptInTheNotes() throws {
        let result = try RecipeFileImporter.parse(Data(RecipeBuilderSamples.partial.utf8))
        #expect(result.draft.nutrition == nil, "Partial data is never presented as complete")
        #expect(result.missing == ["Nutrition (only partly known)"])
        #expect(result.draft.notes == "Incomplete nutrition from the source (whole recipe): 320 kcal · fat 9 g")
        #expect(result.draft.meals == [.breakfast])
        #expect(result.draft.prepMinutes == nil)
        #expect(result.draft.prepMethod == nil)
        #expect(result.draft.source == "Instagram", "Without a URL, the platform is the source")
        #expect(result.imagePath == nil, "Placeholder = no picture")
        #expect(result.draft.ingredients.first == IngredientLine(quantity: 2, unit: "slice", name: "pan"))
    }

    @Test func totalTimeWinsAndSeparateTimesGoToTheNotes() throws {
        let result = try RecipeFileImporter.parse(RecipeBuilderSamples.complete(replacing: [
            "\"cookMinutes\": 25,": "\"cookMinutes\": 25, \"totalMinutes\": 70, \"sourceText\": \"Pollo al curry...\","
        ]))
        #expect(result.draft.prepMinutes == 70, "The total includes resting time; it is not recalculated")
        #expect(result.draft.notes.contains("Preparation 10 min · Cooking 25 min · Total 70 min"))
    }

    @Test func emptyAndMissingFields() throws {
        let data = Data("""
        {"format": "nutrifit-recipe", "formatVersion": 1, "uuid": "8b51cc81-1602-42ba-85b0-c68b3ea6c493",
         "name": "  Solo nombre  ", "servings": 1, "cookMinutes": 15,
         "ingredients": [{"text": "200 g de arroz"}]}
        """.utf8)
        let result = try RecipeFileImporter.parse(data)
        #expect(result.draft.title == "Solo nombre")
        #expect(result.draft.prepMinutes == 15)
        #expect(result.draft.ingredients == [IngredientLine(quantity: 200, unit: "g", name: "arroz")], "Read from the text when not split")
        #expect(result.draft.notes.isEmpty)
        #expect(result.missing == ["Nutrition", "Instructions"])
    }

    @Test(arguments: [
        ["\"nutrifit-recipe\"": "\"something-else\""],
        ["\"formatVersion\": 1": "\"formatVersion\": 2"],
        ["0FB6F613-0F82-4C0D-8D5C-C7B830455A1A": "not-a-uuid"],
        ["\"servings\": 4": "\"servings\": null"],
        ["\"servings\": 4": "\"servings\": 0"],
        ["\"name\": \"Pollo al curry\"": "\"name\": \"  \""],
        ["\"kcal\": 450": "\"kcal\": -450"],
        ["\"quantity\": 400": "\"quantity\": 0"]
    ])
    func invalidFilesAreRejected(changes: [String: String]) {
        #expect(throws: NutriFitError.self) {
            try RecipeFileImporter.parse(RecipeBuilderSamples.complete(replacing: changes))
        }
    }

    @Test func notJSON() {
        #expect(throws: NutriFitError.invalidInput(field: "Recipe file", reason: "This is not a NutriFit Recipe Builder file.")) {
            try RecipeFileImporter.parse(Data("{ nope".utf8))
        }
    }

    @Test func imagesOutsideTheFolderAreIgnored() throws {
        let result = try RecipeFileImporter.parse(RecipeBuilderSamples.complete(replacing: [
            "images/0001-pollo-al-curry.jpg": "../secret.jpg"
        ]))
        #expect(result.imagePath == nil)
        #expect(result.missing == ["Image"])
    }

    @Test func fileNamesInAFolder() {
        let names = ["index.json", "0002-b.json", ".0001-a.json.icloud", "notes.txt", ".tmp-x.json", "0003-C.JSON"]
        #expect(RecipeFileImporter.recipeFileNames(in: names) == ["0001-a.json", "0002-b.json", "0003-C.JSON"])
    }
}
