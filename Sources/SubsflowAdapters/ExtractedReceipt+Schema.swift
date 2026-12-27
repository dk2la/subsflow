import Foundation
import FoundationModels

extension ExtractedReceipt {
    /// The JSON Schema of this type in the form that strict structured output needs: every property is
    /// required, and one that can be missing is null instead.
    ///
    /// It is made from the schema Apple's model gets, so that both models are asked for the same thing.
    static func strictSchema() throws -> [String: Any] {
        let data = try JSONEncoder().encode(generationSchema)
        return strict(try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func strict(_ value: Any) -> Any {
        if let list = value as? [Any] { return list.map(strict) }
        guard var schema = value as? [String: Any] else { return value }

        // Apple's own additions, and a limit that some providers reject.
        for name in ["x-order", "title", "maxItems"] where !(schema[name] is [String: Any]) {
            schema[name] = nil
        }
        schema = schema.mapValues(strict)
        if var properties = schema["properties"] as? [String: Any] {
            let required = schema["required"] as? [String] ?? []
            for (name, property) in properties where !required.contains(name) {
                properties[name] = ["anyOf": [property, ["type": "null"]]]
            }
            schema["properties"] = properties
            schema["required"] = properties.keys.sorted()
        }
        return schema
    }
}
