# PDF Board

An iPad app for teaching from PDFs: write with Apple Pencil, point with a laser, turn pages with no animation, and record only the page.

- Made for iPad Air (5th generation) with Apple Pencil (2nd generation). iPadOS 16 or later.
- Swift and UIKit. No packages to install.

## Install it on the iPad

You need a Mac with Xcode 16 or later, the iPad, and a cable.

1. Open `PDFBoard.xcodeproj`.
2. In Xcode > Settings > Accounts, sign in with an Apple Account. A free one works.
3. Select the PDFBoard project, then the PDFBoard target, then Signing & Capabilities. Choose your team.
4. Change the Bundle Identifier from `com.example.pdfboard` to something of your own, such as `com.yourname.pdfboard`.
5. Connect the iPad, unlock it, and tap Trust.
6. On the iPad, turn on Settings > Privacy & Security > Developer Mode. It restarts. The switch appears after Xcode has seen the iPad.
7. Choose the iPad at the top of the Xcode window. Set Product > Scheme > Edit Scheme > Run > Build Configuration to Release, which makes writing smoother. Press Run.
8. If the iPad refuses to open the app, go to Settings > General > VPN & Device Management and trust the developer.

With a free Apple Account the app stops opening after 7 days. Run it again from Xcode with the same Bundle Identifier. The documents stay if the app is not deleted first. With a paid Apple Developer Program membership it lasts about a year.

On iPadOS 26 or later, choose Settings > Multitasking & Gestures > Full Screen Apps, so that no window frame shows around the page.

## Please test on the iPad

If the build stops, send back the full error text.

| Test | Expected |
| --- | --- |
| Tap the right half with a finger | Next page at once, no animation |
| Tap the left third | Previous page |
| Write with your palm resting on the page | Only the Pencil writes; the page does not turn |
| Pointer: Dot and Trail, Normal and Neon | It stays for the chosen time after the Pencil is lifted |
| Full screen, then a two-finger tap | Only the page; then the tools appear |
| Record with sound | The video shows only the page, and the voice is in step |
| Record with the microphone button off | A video with no sound track |
| Hold the microphone button | A list of microphones, with AirPods if connected |
| Pause, then resume | No gap, and the voice stays in step |

## Web app

`web/` is the same tool for a browser. It needs no Mac. Host the folder on any HTTPS address, open it in Safari on the iPad, then tap Share > Add to Home Screen. After that it opens like an app and works offline. Files and ink stay on that iPad.

## Where things are

| File | Job |
| --- | --- |
| `BoardView.swift` | Touches, palm rejection, the page, the ink and the pointer |
| `Recorder.swift` | Builds the video from the page, not from the screen |
| `PageRenderer.swift` | Draws pages ahead of time; PDF export |
| `Drawing.swift` | How strokes, neon and paper look |
| `MainViewController.swift` | Connects everything |
| `Bars.swift`, `Panels.swift` | Toolbar, options, files and pages |
| `Theme.swift` | Colours, font and logo |
| `Model.swift`, `Store.swift` | Data and saving |
| `web-test/` | Browser test of the web app |
| `SelfTest.swift` | Timings and a test video; Debug builds only |

## Licences

The Geist typeface is under the SIL Open Font License; see `PDFBoard/Fonts/OFL.txt`. The web app also uses pdf.js (Apache 2.0), pdf-lib (MIT) and Lucide icons (ISC).
