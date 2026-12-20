import Foundation
import MCP

/// A small JSON Schema checker for the spec's tool schemas.
///
/// It knows `type`, `enum`, `properties`, `required`, `additionalProperties`, `items`, `minItems`,
/// `maxItems`, `minimum`, `maximum` and `minLength`. Any other keyword that could change what is valid
/// (`oneOf`, `$ref` and so on) is reported as a problem rather than skipped, so a schema never passes
/// because the checker didn't understand it.
public enum SchemaCheck {
    private static let understood: Set<String> = [
        "type", "enum", "properties", "required", "additionalProperties", "items",
        "minItems", "maxItems", "minimum", "maximum", "minLength"
    ]
    private static let annotations: Set<String> = ["description", "default", "title", "examples", "$schema"]

    /// What is wrong with `value` against `schema`, one line each. Empty when it conforms.
    public static func problems(_ value: Value, against schema: Value, at path: String = "$") -> [String] {
        guard let schema = schema.objectValue else { return ["\(path): the schema is not an object"] }
        var found: [String] = []
        for key in schema.keys where !understood.contains(key) && !annotations.contains(key) {
            found.append("\(path): unsupported schema keyword \(key)")
        }

        if let type = schema["type"], !matches(value, type: type) {
            return found + ["\(path): expected \(Json.text(type)), got \(kind(of: value))"]
        }
        if let allowed = schema["enum"]?.arrayValue, !allowed.contains(value) {
            found.append("\(path): \(Json.text(value)) is not one of \(Json.text(.array(allowed)))")
        }

        switch value {
        case .object(let object):
            let properties = schema["properties"]?.objectValue ?? [:]
            for name in schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? [] where object[name] == nil {
                found.append("\(path): missing \(name)")
            }
            for (name, member) in object.sorted(by: { $0.key < $1.key }) {
                if let property = properties[name] {
                    found += problems(member, against: property, at: "\(path).\(name)")
                } else if schema["additionalProperties"]?.boolValue == false {
                    found.append("\(path): unexpected property \(name)")
                } else if let extra = schema["additionalProperties"], extra.objectValue != nil {
                    found += problems(member, against: extra, at: "\(path).\(name)")
                }
            }
        case .array(let items):
            if let minimum = schema["minItems"]?.intValue, items.count < minimum {
                found.append("\(path): needs at least \(minimum) items, has \(items.count)")
            }
            if let maximum = schema["maxItems"]?.intValue, items.count > maximum {
                found.append("\(path): needs at most \(maximum) items, has \(items.count)")
            }
            if let itemSchema = schema["items"] {
                for (index, item) in items.enumerated() {
                    found += problems(item, against: itemSchema, at: "\(path)[\(index)]")
                }
            }
        case .int, .double:
            if let number = value.numberValue {
                if let minimum = schema["minimum"]?.numberValue, number < minimum {
                    found.append("\(path): \(number) is below the minimum \(minimum)")
                }
                if let maximum = schema["maximum"]?.numberValue, number > maximum {
                    found.append("\(path): \(number) is above the maximum \(maximum)")
                }
            }
        case .string(let text):
            if let minimum = schema["minLength"]?.intValue, text.count < minimum {
                found.append("\(path): shorter than \(minimum) characters")
            }
        default:
            break
        }
        return found
    }

    /// Keywords in the schema itself that the checker doesn't know, at any depth. A typo, or a comma that
    /// split a description into extra keys in the YAML, shows up here instead of as a schema that
    /// quietly allows more than it should.
    public static func vocabularyProblems(_ schema: Value, at path: String = "$") -> [String] {
        guard let object = schema.objectValue else { return ["\(path): the schema is not an object"] }
        var found = object.keys.sorted().filter { !understood.contains($0) && !annotations.contains($0) }
            .map { "\(path): unknown schema keyword \($0)" }
        for (name, property) in (object["properties"]?.objectValue ?? [:]).sorted(by: { $0.key < $1.key }) {
            found += vocabularyProblems(property, at: "\(path).\(name)")
        }
        if let items = object["items"] { found += vocabularyProblems(items, at: "\(path)[]") }
        if let extra = object["additionalProperties"], extra.objectValue != nil {
            found += vocabularyProblems(extra, at: "\(path).*")
        }
        return found
    }

    private static func matches(_ value: Value, type: Value) -> Bool {
        if let names = type.arrayValue { return names.contains { matches(value, type: $0) } }
        switch (type.stringValue, value) {
        case ("object", .object), ("array", .array), ("string", .string), ("boolean", .bool), ("null", .null):
            return true
        case ("number", .int), ("number", .double), ("integer", .int):
            return true
        case ("integer", .double(let number)):
            return number == number.rounded() && number.isFinite
        default:
            return false
        }
    }

    private static func kind(of value: Value) -> String {
        switch value {
        case .null: "null"
        case .bool: "boolean"
        case .int, .double: "number"
        case .string: "string"
        case .array: "array"
        case .object: "object"
        }
    }
}
