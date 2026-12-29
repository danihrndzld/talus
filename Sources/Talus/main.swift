import Foundation
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "--render" { exit(CommandLineRender.run(Array(arguments.dropFirst()))) }
if arguments.contains("--help") { print(CommandLineRender.help); exit(0) }
Prefs.setup()
TalusApp.main()
