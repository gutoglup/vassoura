import CommandKit
import Foundation

@main
struct VassouraCLI {
  static func main() async {
    let command = Command(
      // Unbuffered: an MCP client waits for each line.
      write: { FileHandle.standardOutput.write(Data(($0 + "\n").utf8)) },
      readLine: { Swift.readLine() },
      isInteractive: isatty(STDIN_FILENO) != 0
    )
    exit(await command.run(Array(CommandLine.arguments.dropFirst())))
  }
}
