import Foundation

// ---------------------------------------------------------------------------
// ShellAccess: what runs commands, and which commands are never typed
//
// Both are nets for mistakes, not a sandbox: a shell has endless ways to
// write the same command. What keeps a coding agent out of a shell is that it
// may not work in terminals, and that in an editor the person clicks for each
// of its steps.
// ---------------------------------------------------------------------------

/// Editors that run code: most have a terminal in their window, the others
/// run what is written in them.
private let editorBundleIds: Set<String> = [
    "com.apple.dt.xcode", "com.microsoft.vscode", "com.microsoft.vscodeinsiders", "com.vscodium",
    "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "com.google.antigravity", "dev.kiro.desktop",
    "dev.zed.zed", "dev.zed.zed-preview", "com.google.android.studio", "com.panic.nova",
    "com.rstudio.desktop", "org.rstudio.rstudio", "com.rstudio.positron", "org.gnu.emacs", "org.vim.macvim",
]
/// For copies whose identifier is another one. Whole names only: "Code" and
/// "Cursor" are part of many others.
private let editorNames: Set<String> = [
    "xcode", "code", "code - insiders", "visual studio code", "visual studio code - insiders", "vscodium",
    "cursor", "windsurf", "antigravity", "kiro", "trae", "zed", "zed preview", "android studio", "nova",
    "rstudio", "positron", "emacs", "macvim", "intellij idea", "intellij idea ce", "pycharm", "pycharm ce",
    "webstorm", "goland", "clion", "rider", "rubymine", "phpstorm", "rustrover", "datagrip", "dataspell", "fleet",
]

/// True for an editor through which text becomes a running program. An agent
/// may work there while the person watches: every step waits for a click.
public func runsCode(name: String?, bundleId: String?) -> Bool {
    let id = bundleId?.lowercased() ?? ""
    return editorBundleIds.contains(id) || id.hasPrefix("com.jetbrains.")
        || editorNames.contains(name?.trimmingCharacters(in: .whitespaces).lowercased() ?? "")
}

/// Shell text Skyfall will not type, even after a confirmation.
public func isDeniedTypedText(_ text: String) -> Bool {
    // One spelling: a continued line is one line, and any run of blanks is one.
    let shell = text.lowercased()
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\\\n", with: " ")
        .replacingOccurrences(of: "[^\\S\\n]+", with: " ", options: .regularExpression)
    let needles = ["sudo ", "rm -rf", "rm -fr", ":(){", ":() {", "mkfs", "dd if="]
    if needles.contains(where: { shell.contains($0) }) { return true }
    return forcesRecursiveRemoval(shell) || runsDownload(shell)
}

/// `rm` with both flags, however they are written: `-r -f`, `-Rfv`,
/// `--recursive --force`, before or after the path.
private func forcesRecursiveRemoval(_ shell: String) -> Bool {
    shell.split(whereSeparator: { ";|&\n()`".contains($0) }).contains { command in
        let words = command.split(separator: " ").map(String.init)
        guard let rm = words.firstIndex(where: { commandName($0) == "rm" }) else { return false }
        // After `--` everything is a path.
        let flags = words[(rm + 1)...].prefix { $0 != "--" }.filter { $0.hasPrefix("-") }
        func has(_ letter: Character, _ long: String) -> Bool {
            flags.contains { $0 == long || !$0.hasPrefix("--") && $0.contains(letter) }
        }
        return has("r", "--recursive") && has("f", "--force")
    }
}

/// What runs a program it is given on its input.
private let interpreters: Set<String> = [
    "sh", "bash", "zsh", "dash", "ksh", "fish", "python", "python3", "perl", "ruby", "node", "osascript",
]

/// A download that is run without being looked at: `curl … | bash`,
/// `bash <(curl …)`, `sh -c "$(curl …)"`, `eval "$(wget …)"`.
private func runsDownload(_ shell: String) -> Bool {
    func matches(_ pattern: String) -> Bool { shell.range(of: pattern, options: .regularExpression) != nil }
    let names = interpreters.sorted().joined(separator: "|")
    if matches("(^|[\\s;|&(/])(\(names)|eval|source|\\.) [^\\n;|]*(<\\(|\\$\\(|`) ?(\\S*/)?(curl|wget)\\b") { return true }
    // A pipe at the end of a line goes on in the next one.
    let joined = shell.replacingOccurrences(of: "\\| ?\\n\\s*", with: "| ", options: .regularExpression)
        .replacingOccurrences(of: "||", with: "\n").replacingOccurrences(of: "&&", with: "\n")
    return joined.split(whereSeparator: { "\n;".contains($0) }).contains { line in
        let parts = line.split(separator: "|")
        guard let from = parts.firstIndex(where: { part in
            part.split(separator: " ").contains { ["curl", "wget"].contains(commandName(String($0))) }
        }) else { return false }
        return parts[(from + 1)...].contains { part in
            // "|& bash", "| env X=1 bash", "| /bin/bash"
            let words = part.split(whereSeparator: { " &)\"'`".contains($0) }).map(String.init)
            let first = words.first { !["env", "command", "exec", "nohup"].contains($0) && !$0.contains("=") }
            return first.map { interpreters.contains(commandName($0)) } ?? false
        }
    }
}

/// "rm" for `/bin/rm` and `\rm`.
private func commandName(_ word: String) -> String {
    String(word.split(whereSeparator: { "/\\\"'".contains($0) }).last ?? "")
}
