// input-source.swift register <app>   tells the system about an input method, and says what is left to do
// input-source.swift status <app>     says whether it is among the input sources
import Carbon
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3, let id = Bundle(path: arguments[2])?.bundleIdentifier else {
    print("usage: input-source.swift register|status <app>")
    exit(2)
}

if arguments[1] == "register" {
    let status = TISRegisterInputSource(URL(filePath: arguments[2]) as CFURL)
    guard status == noErr else {
        print("The system did not register it (\(status)). Log out, log in and try again.")
        exit(1)
    }
}

let filter = [kTISPropertyBundleID as String: id] as CFDictionary
let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] ?? []
let isAdded = sources.contains { source in
    guard let value = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsEnabled) else { return false }
    return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(value).takeUnretainedValue())
}
if !isAdded {
    print("""
        It is not among the input sources yet. Add it once in System Settings:
          Keyboard > Input Sources > Edit... > + > Japanese > Sururi
        If it is not in that list, log out and in again.
        """)
} else if arguments[1] == "register" {
    print("The next key starts the new version.")
} else {
    print("It is among the input sources.")
}
