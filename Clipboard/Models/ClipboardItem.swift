import Cocoa

enum ClipboardItem: Codable, Hashable {
    case text(String)
    case image(Data)
    case url(String, URLMetadata?)
    case file(URL, FileMetadata)
    case richText(Data)
    case code(String, CodeMetadata?)
    
    var isText: Bool {
        switch self {
        case .text, .url, .code: true
        default: false
        }
    }
    
    var id: String {
        switch self {
        case .text(let str): "text_\(str.prefix(100).hashValue)"
        case .image(let data): "image_\(data.prefix(1000).hashValue)"
        case .url(let url, _): "url_\(url.prefix(100).hashValue)"
        case .file(let fileURL, _): "file_\(fileURL.path.hashValue)"
        case .richText(let data): "richtext_\(data.prefix(1000).hashValue)"
        case .code(let code, _): "code_\(code.prefix(100).hashValue)"
        }
    }
    
    var searchableText: String {
        switch self {
        case .text(let str):
            return str
        case .url(let url, let metadata):
            var result = url
            if let title = metadata?.title { result += " \(title)" }
            if let domain = metadata?.domain { result += " \(domain)" }
            return result
        case .file(let fileURL, let metadata):
            var result = fileURL.path
            result += " \(metadata.fileName)"
            if let fileType = metadata.fileType { result += " \(fileType)" }
            return result
        case .richText(let data):
            if let attributedString = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data) {
                return attributedString.string
            }
            return ""
        case .code(let code, _):
            return code
        case .image:
            return ""
        }
    }
    
    private enum CodingKeys: String, CodingKey {
        case type, content, url, metadata, filePath, language
    }
    
    private enum ItemType: String, Codable {
        case text, image, url, file, richText, code
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(ItemType.self, forKey: .type)
        switch type {
        case .text:
            self = .text(try container.decode(String.self, forKey: .content))
        case .image:
            self = .image(try container.decode(Data.self, forKey: .content))
        case .url:
            let url = try container.decode(String.self, forKey: .url)
            let metadata = try? container.decode(URLMetadata.self, forKey: .metadata)
            self = .url(url, metadata)
        case .file:
            let filePath = try container.decode(String.self, forKey: .filePath)
            let metadata = try container.decode(FileMetadata.self, forKey: .metadata)
            self = .file(URL(fileURLWithPath: filePath), metadata)
        case .richText:
            self = .richText(try container.decode(Data.self, forKey: .content))
        case .code:
            let code = try container.decode(String.self, forKey: .content)
            let metadata = try? container.decode(CodeMetadata.self, forKey: .metadata)
            self = .code(code, metadata)
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let string):
            try container.encode(ItemType.text, forKey: .type)
            try container.encode(string, forKey: .content)
        case .image(let data):
            try container.encode(ItemType.image, forKey: .type)
            try container.encode(data, forKey: .content)
        case .url(let url, let metadata):
            try container.encode(ItemType.url, forKey: .type)
            try container.encode(url, forKey: .url)
            if let metadata { try container.encode(metadata, forKey: .metadata) }
        case .file(let fileURL, let metadata):
            try container.encode(ItemType.file, forKey: .type)
            try container.encode(fileURL.path, forKey: .filePath)
            try container.encode(metadata, forKey: .metadata)
        case .richText(let data):
            try container.encode(ItemType.richText, forKey: .type)
            try container.encode(data, forKey: .content)
        case .code(let code, let metadata):
            try container.encode(ItemType.code, forKey: .type)
            try container.encode(code, forKey: .content)
            if let metadata { try container.encode(metadata, forKey: .metadata) }
        }
    }
}
