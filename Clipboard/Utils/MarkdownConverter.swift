import Foundation

enum MarkdownConverter {
    static func toHTML(_ markdown: String) -> String {
        var html = ""
        let lines = markdown.components(separatedBy: .newlines)
        var inList = false
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            if trimmed.isEmpty {
                html += "<br>"
                if inList {
                    html += "</ul>"
                    inList = false
                }
                continue
            }
            
            if trimmed.hasPrefix("# ") {
                html += "<h1>\(String(trimmed.dropFirst(2)))</h1>"
            } else if trimmed.hasPrefix("## ") {
                html += "<h2>\(String(trimmed.dropFirst(3)))</h2>"
            } else if trimmed.hasPrefix("### ") {
                html += "<h3>\(String(trimmed.dropFirst(4)))</h3>"
            } else if trimmed.hasPrefix("- ") {
                if !inList {
                    html += "<ul>"
                    inList = true
                }
                html += "<li>\(String(trimmed.dropFirst(2)))</li>"
            } else {
                if inList {
                    html += "</ul>"
                    inList = false
                }
                html += "<p>\(trimmed)</p>"
            }
        }
        
        if inList { html += "</ul>" }
        return html
    }
}
