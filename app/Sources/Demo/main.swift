// Makes the demo of the README: `make demo`.
//
//   Demo <folder>
//
// A script of keys (Story.swift) goes through the real parts of the input method: the session, the
// engine, the dictionary, a history of made-up sentences in a folder of its own, and the views of the
// window of choices and of the history window. After each key those views are drawn into a frame.
// Nothing is put on the screen, and nothing that belongs to an installed Sururi is touched.
//
// What is not real: the sheet of paper, the line with the keys and the captions are drawn around it
// (Stage.swift), and so are the shadows of the windows. The speed of the keys comes from the script.
//
// It writes, for the languages ja and en and the looks light and dark:
//
//   demo-<language>-<look>.png    the animation, as an animated PNG
//   still-<language>-<look>.png   one frame of it, for people who want nothing to move
//   history-<look>.png            the window of the history by itself, for the site
//   demo.json                     what happened at each key
//
// The form of demo.json. Texts are those that were shown, and times are in milliseconds. What is said to
// be missing has no entry at all.
//
//   duration        how long the whole takes
//   scenes[]        id, and caption.ja, caption.en, meaning.en
//   steps[]         one for each key, in order:
//     scene         the id of its scene
//     at, for       when it comes, and how long what it leads to is shown
//     key           what was pressed: a character, or "space", "tab", "enter", "down", or "menu" for
//                   opening the history from the input menu. Empty at the start of a scene.
//     committed     what this key put into the text for good, or an empty string
//     text          everything that is in the field for good
//     marked[]      what is shown inline behind it, in parts: text, and style, which is "typing",
//                   "phrase" or "focused"
//     choices       the window of choices, missing while it is closed: kind ("suggestions" while typing,
//                   "candidates" in a conversion), selected (the place in rows, missing if none is),
//                   count (of all choices), and rows[] in sight with text and mark ("used" for one from
//                   the history, "correction" for もしかして, missing for others)
//     search        the history window, missing while it is closed: shown (the query as it is shown),
//                   keys (as typed), selected (the place in rows, missing if there are none), and
//                   rows[] with text, date, and found[], the parts of the text that match, as
//                   [start, end] in UTF-16 units
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
guard CommandLine.arguments.count >= 2 else {
    print("usage: Demo <folder>")
    exit(2)
}
let folder = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)

// Views need an application, but this one has no icon and no window on the screen.
NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if CommandLine.arguments.count > 2 {
            try await welcome(Array(CommandLine.arguments.dropFirst(2)), into: folder)
        } else {
            try await perform(into: folder)
        }
        exit(0)
    } catch {
        print("failed: \(error)")
        exit(1)
    }
}
RunLoop.main.run()
