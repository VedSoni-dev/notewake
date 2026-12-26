import Foundation
import NotewakeKit

let server = MCPServer()
while let line = readLine(strippingNewline: true) {
    if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
    if let answer = server.handle(line) { FileHandle.standardOutput.write(Data((answer + "\n").utf8)) }
}
