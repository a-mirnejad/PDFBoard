<p align="center"><img src="docs/icon.png" width="112" alt=""></p>
<h1 align="center">PDF Board</h1>
<p align="center">Teach from a PDF. Write with a pen, point with a laser, and record only the page.</p>

![PDF Board on a tablet](docs/tablet.png)

PDF Board is made for recording lessons on a tablet. The next page appears at once with no animation, your palm never disturbs the writing, and the video shows the page alone, never the toolbar.

It runs on iPad, iPhone, Android tablets and phones, and in the browser on a computer. Everything stays on your device: there is no account, no server and no tracking.

## Features

**Pages**
- Tap the right third for the next page and the left third for the previous one. No animation.
- Swipe left or right with one finger. You can turn this off in the menu.
- Double tap or pinch to zoom, up to 6 times. Drag to move around.
- Add blank, lined, grid or dark pages, or pages from another PDF. Duplicate, reorder and delete them.
- Start a 4:3 or 16:9 notebook without a PDF.

**Writing**
- Pen with pressure, neon pen, highlighter, and an eraser that removes whole strokes or only what it passes over. Undo and redo.
- Palm rejection: once a pen is used, only the pen writes and only fingers turn pages.
- A pen's side button or eraser end erases. In the iPad app, double tapping the Pencil switches to the eraser and back.
- No pen? Turn on "Draw with finger". Two fingers then turn the page, and swiping up with two leaves full screen.

**Laser pointer**
- A dot or a trail, in normal or neon colours. It stays for 0 to 10 seconds after you lift the pen, then fades.

**Recording**
- The video is built from the page, your ink and the pointer. Toolbars, notifications and the rest of the screen are never in it.
- With or without sound. Pause and resume.
- Save it to Photos or Gallery, or as a file on a computer. A video that is not saved waits in Recordings on the first screen.

**On a computer**
- Add PDFs by dropping them on the window, or copy the file and press Ctrl+V.
- Write with the mouse. Hold the right button to erase without changing the tool.
- One notch of the wheel, or one swipe on a touchpad, turns one page.
- In full screen, move to the top edge for the tools.
- Every tool has a key. See [Mouse and keyboard](#mouse-and-keyboard).

**Also**
- Full screen shows nothing but the page. Swipe up to leave it.
- Export the PDF with your ink as real vector lines.
- Works offline. Light and dark.
- The Android app speaks English and Persian (فارسی). It asks on the first start, and you can switch later in the menu.

| Full screen | Phone |
| --- | --- |
| ![Full screen](docs/full-screen.png) | ![Phone](docs/phone.png) |

## Get it

| Device | How |
| --- | --- |
| **Android** | Download `PDFBoard-x.y.z.apk` from [Releases](../../releases) and open it. Android asks you to allow installs from that app once. |
| **iPad or iPhone, simplest** | Use the web app: open it in Safari, then Share > Add to Home Screen. |
| **iPad or iPhone, as an app** | Build it with Xcode, or sign the IPA from [Releases](../../releases) with your own Apple Account. See [below](#ipad-and-iphone-app). |
| **Computer** | Open the web app in Chrome or Edge. To install it, use the install button in the address bar; it then opens in its own window, and Windows can offer it under Open with for PDF files. |

The web app is the `web` folder. Host it on any HTTPS address; there is nothing to build and no server code. With Cloudflare, `wrangler.jsonc` is ready to use.

## Compatibility

| | Needs | Tested on |
| --- | --- | --- |
| Android app | Android 10 or later, with an up-to-date Android System WebView | Android 14 (phone size), 15 and 16 (tablet size), in emulators |
| iPad and iPhone app | iPadOS or iOS 16 or later | iPadOS 26.2 and iOS 18.5, in simulators |
| Web app | A current Safari, Chrome or Edge. Recording in Safari needs iPadOS 14.3 or later | iPad Air (5th generation) with Apple Pencil (2nd generation); Chrome with a mouse, keyboard and simulated pen |

Emulators have no real pen, palm or hardware video encoder. If you try PDF Board on a device that is not listed here, please [open an issue](../../issues) and say how it went.

### Pens

| Pen | Works | Notes |
| --- | --- | --- |
| Apple Pencil Pro, 2nd generation | Yes | Pressure. Double tap for the eraser, in the app |
| Apple Pencil 1st generation | Yes | Pressure |
| Apple Pencil (USB-C) | Yes | [Has no pressure](https://www.apple.com/apple-pencil/), so lines have an even width |
| Samsung S Pen, and pens for other Android devices with an active digitizer (USI, Wacom and similar) | Yes | Pressure if the pen has it. Side button or eraser end erases, if the device passes it on |
| Pens for iPad from other makers | Yes | Even width if the pen has no pressure |
| Simple rubber-tip pens | Partly | The device sees them as a finger. Turn on "Draw with finger"; there is no palm rejection |

The app uses whatever the system reports as a pen, so there is no list of approved models. Only the pens under "Tested on" have been tried by hand.

Which Pencil fits which iPad ([Apple's list](https://support.apple.com/en-us/108937)):

| Pencil | iPad |
| --- | --- |
| Pro | iPad Pro (M4, M5), iPad Air (M2, M3, M4), iPad mini (A17 Pro, A20 Pro) |
| USB-C | All of the above, iPad Pro 11-inch (1st to 4th gen), iPad Pro 12.9-inch (3rd to 6th gen), iPad Air (4th, 5th gen), iPad (10th gen, A16), iPad mini (6th gen), iPhone Duo |
| 2nd generation | iPad Pro 11-inch (1st to 4th gen), iPad Pro 12.9-inch (3rd to 6th gen), iPad Air (4th, 5th gen), iPad mini (6th gen) |
| 1st generation | iPad (6th to 10th gen, A16), iPad Air (3rd gen), iPad mini (5th gen), iPad Pro 9.7-inch, 10.5-inch and 12.9-inch (1st, 2nd gen) |

### Mouse and keyboard

| Do | With |
| --- | --- |
| Next page | Wheel down, Right, Down, Page Down, Space |
| Previous page | Wheel up, Left, Up, Page Up, Shift+Space |
| First, last page | Home, End |
| Erase | Drag with the right mouse button, or hold the pen's side button. On a touchpad, press E and drag with one finger |
| Zoom | Ctrl and the wheel, Ctrl and `+` or `-`, Ctrl+0 for the whole page |
| Move a zoomed page | Wheel, touchpad, Up, Down |
| Tools | P pen, H highlighter, L pointer, E eraser |
| Record, stop | R |
| Full screen | F, and Esc to leave |
| Add a PDF | Drop it on the window, or copy the file and press Ctrl+V |
| Undo, redo | Ctrl+Z, Ctrl+Y or Ctrl+Shift+Z |

On a Mac, use Command in place of Ctrl for zoom keys, undo and redo. The keys also work while the keyboard is set to Persian. Turn off "Swipe or wheel turns pages" in the menu if the wheel gets in the way.

### Known limits

- On an iPad or iPhone, only the installed app can appear in the Share panel of a PDF. [Safari does not offer this to web apps](https://bugs.webkit.org/show_bug.cgi?id=194593); there, save the file to Files and use Open PDF.
- Video is MP4 on iPad and iPhone. On Android it is MP4 where the device can make it in hardware, otherwise WebM at up to 1280 pixels. The app tries the formats once and remembers the first that works.
- PDFs with a password do not open. Make an unlocked copy first.
- Files and ink are kept on one device and do not sync. Deleting the app deletes them, so export what matters.
- The web, iPad and iPhone versions are in English only.

## Privacy

PDFs, ink and recordings are stored only on your device. The app sends nothing anywhere; the Android app does not even have permission to use the internet. The microphone is used only while you record with sound on. The full text is in the [privacy policy](PRIVACY.md).

## iPad and iPhone app

You need a Mac with Xcode 16 or later.

1. Open `PDFBoard.xcodeproj`. In Signing & Capabilities choose your team; a free Apple Account works.
2. Change the Bundle Identifier to something of your own.
3. Connect the device, turn on Settings > Privacy & Security > Developer Mode on it, choose it at the top of Xcode and press Run.
4. If it refuses to open, trust the developer in Settings > General > VPN & Device Management.

With a free account the app stops opening after 7 days; run it again from Xcode. Your files stay as long as you do not delete the app.

Without a Mac, a tool such as AltStore or Sideloadly can sign the unsigned IPA with your own Apple Account. The same 7 days apply.

## Building the Android app

Install the Android SDK, JDK 17 and Gradle 8.14, then:

```
cd android
gradle assembleDebug
```

## How it is made

One page, `web/index.html`, is the whole app. The iPad and Android apps contain that page and add what a browser cannot do alone: saving straight to the gallery, a hidden status bar, opening PDFs from other apps, and the Pencil's double tap.

| Path | What it is |
| --- | --- |
| `web/` | The app: plain HTML, CSS and JavaScript |
| `PDFBoard/`, `PDFBoard.xcodeproj` | The iPad and iPhone app, in Swift |
| `android/` | The Android app, in Java, with no libraries |
| `web-test/`, `android/test.py` | Tests with real touches in a browser, simulator and emulator; `web-test/desk.py` is for the computer |
| `.github/workflows/` | Runs those tests by hand, and makes a release when a `v*` tag is pushed |

An earlier iPad app written wholly in Swift is kept in the `native-swift` branch and is no longer updated.

## Contributing

Bug reports and pull requests are welcome. For a bug, please give the device, the system version, the pen, and what you did.

## Licence

[MIT](LICENSE). PDF Board includes [pdf.js](https://github.com/mozilla/pdf.js) (Apache 2.0), [pdf-lib](https://github.com/Hopding/pdf-lib) (MIT), [Lucide](https://lucide.dev) icons (ISC) and the [Geist](https://github.com/vercel/geist-font) and [Vazirmatn](https://github.com/rastikerdar/vazirmatn) typefaces (SIL Open Font License). Their texts are in `licences/`.

PDF Board is not connected with Apple, Samsung or Google. Product names belong to their owners.
