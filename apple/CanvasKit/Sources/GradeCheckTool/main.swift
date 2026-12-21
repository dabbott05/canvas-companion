import CanvasKit
import Foundation

// Checks the grade engine against the totals Canvas shows (#5), for every active course you're
// a student in. It only reads from Canvas, and never prints the token.
//
//   printf "Canvas token: "; read -rs CANVAS_DEV_TOKEN; echo; export CANVAS_DEV_TOKEN
//   CANVAS_DEV_BASE_URL=https://school.instructure.com swift run grade-check
//   unset CANVAS_DEV_TOKEN
//
// That asks for the token without showing it, so it isn't saved in your shell history.
//
// Against the mock Canvas (npm run mock:canvas in the repository root):
//
//   CANVAS_DEV_BASE_URL=http://127.0.0.1:4010 CANVAS_DEV_TOKEN=mock-token swift run grade-check
//
// --details shows how every course's assignment groups add up, not just the ones that differ.
// Exits with 1 when a course differs or can't be loaded.

let environment = ProcessInfo.processInfo.environment
guard let baseURL = environment["CANVAS_DEV_BASE_URL"], let token = environment["CANVAS_DEV_TOKEN"],
      !baseURL.isEmpty, !token.isEmpty
else {
    FileHandle.standardError.write(Data("Set CANVAS_DEV_BASE_URL and CANVAS_DEV_TOKEN. See the top of Sources/GradeCheckTool/main.swift.\n".utf8))
    exit(2)
}

do {
    let client = try CanvasClient(baseURL: baseURL, token: token)
    let checks = try await client.checkGrades()
    print(GradeCheck.report(checks, details: CommandLine.arguments.contains("--details")))
    let allGood = checks.allSatisfy { $0.result == .matches || $0.result == .noCanvasTotal }
    exit(allGood ? 0 : 1)
} catch {
    FileHandle.standardError.write(Data("\(error.message)\n".utf8))
    exit(1)
}
