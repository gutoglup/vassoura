import CommandKit
import Foundation

@main
struct VassouraCLI {
  static func main() async {
    // Before anything looks up text.
    speakEnglish()
    let command = Command(
      // Unbuffered: an MCP client waits for each line.
      write: { FileHandle.standardOutput.write(Data(($0 + "\n").utf8)) },
      readLine: { Swift.readLine() },
      isInteractive: isatty(STDIN_FILENO) != 0
    )
    exit(await command.run(Array(CommandLine.arguments.dropFirst())))
  }

  /// The tool is written in English. Without this, the messages that come from a
  /// module's catalog would follow the Mac's language, in the middle of the rest.
  private static func speakEnglish() {
    var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    arguments["AppleLanguages"] = ["en"]
    UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
  }
}
