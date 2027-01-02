# Simple Browser: notes for Claude Code

Read README.md first. It says what every feature does, and is kept up to date with each version.
This file has what the code and README don't say. Update it when a decision here changes.

## Goal

The simplest browser possible, for browsing together with AI. The core idea is Copy for AI (Cmd+Shift+C): a tab as short text, to paste into any AI chat instead of a screenshot.

## Working rules

- Make changes locally, show them to the owner, and push only after their OK. An OK covers the version it was given for, not later ones.
- Every update raises the version in `mac/Info.plist`: the last number of `CFBundleShortVersionString`, and `CFBundleVersion`. The update button in the app shows only if `CFBundleVersion` went up. Name the version when you report an update.
- One commit per version. Commit only your own changes: others may be working in the same folder. Check that the commit builds by itself.
- Update README.md in the same commit when something that people see changes.
- Never open the real history, bookmarks or collections in `~/Library/Application Support/Simple Browser/`. Use made-up data.

## Code

- `mac/` is a native app in Swift, with AppKit and WebKit and no packages. `mac/build.sh` builds it. Most files start with a comment that says what they are for.
- `Browser.swift` is a window with its tabs, `TopBar.swift` has the tabs, the address row and the shared spacing (`Style`), and `App.swift` has the menus and the theme.
- An earlier version used Electron and was dropped because it felt hacky. Don't go back to it. `describe.js` still has `require('electron')` on purpose: `Describer.swift` gives it a stand-in.
- The bundle ID stays `local.black-browser`, from the app's old name. macOS keeps cookies and sign-ins under it, so changing it signs people out.
- A Windows version is being made on a branch of its own, in C# with WebView2. Both apps must work the same and have the same version number.

## Design decisions

- Keep the flow simple: no questions or pop-ups while downloading, and a failure is one short line.
- Use macOS's own window buttons and full screen for the browser's window, not imitations. The window buttons never hide.
- The top bar is one piece: one spacing unit, and one background in the page's colour (`BarColor`), also where the tabs are at another side. Glass that shows the desktop was tried, and the owner didn't want the wallpaper's colours there. Nor are there lines between the bars and the page: they blend together. The selected tab, the address and the groups of buttons beside it are pieces of Liquid Glass, with round ends for all but the tab, as in Apple Music. Reload, Home, the bookmark button (left of the address, and never blue, as the permissions button and its panel), the extensions and the video tools each have a piece of their own, as the owner asked. At the left or right, all tabs are on one such piece instead, in the site's main colour, and the page is an island of the same height beside it. The theme never changes with the page: in the dark theme the bars stay dark on a white page. White bars there were tried, and the owner didn't want them. Only the piece at a side may be a deep colour in the light theme, as red in a pale shade is pink. How strong the colours are is up to the person (`Ambient`), and 100% is the first setting. The owner asked for that. Back and Forward have the exact measures of those in Finder, and the address row is as high as Finder's toolbar.
- On a website, the address bar starts with the button for the site's permissions, not with the site's icon, as the tab has that. The home screen has no such button. The owner asked for both.
- The tabs can be at any side of the window (`TabPosition`). Away from the top they are in `WindowContent`, and the address row takes their place in `TitleBar`.
- Option+T uses the search above the tabs when they are at a side, as the owner asked. The list over the page (`TabSearch`) is only for the top and bottom, which have no search.
- The order on a tab is the owner's: site icon, sound, name, replay, play, next, close.
- Replay, play and next on a tab show only at the left or right, and only under the mouse. Recently Closed there is one row with a menu, not a list. These, Option+T and the mute button come from the owner's Chrome extension, Enhanced Browser. Its window names, tab groups and key labels were left out to keep the tabs simple.
- Closed tabs are kept in memory only, never in a file (`ClosedTabs`).
- The browser's own pages (history, collections, extensions, settings, and the settings of one site) open in their own tab at `simple-browser://`, never over a web page.
- Pages just appear. A site's own slide or fade between pages (View Transitions) is skipped on every site. The owner disliked YouTube's.
- Address suggestions come only from the local history, never from the network.
- The new tab page shows only shortcuts that the person added. Never add sites by itself.
- Shortcut folders look like those in the App Library of an iPhone, and open on glass over the page, not as a page. The owner asked for both.
- A video in a page fills the screen in place, not in a desktop (Space) of its own, as macOS slides over to that. The owner asked for no slide. `PageFullScreen.swift` does it, with methods of WebKit's window that are not public.
- The video player has its own controls. Apple's were tried and rejected.
- A folder in Collections only sorts pages. The files stay in `~/Movies/Simple Browser/<site>/`.
- Downloads don't pass the person's cookies to yt-dlp. Ask before changing that.
- Extensions are Chrome-style, and the code calls them plugins, as `extension` is a word of Swift. They are run by WebKit's own `WKWebExtension`. The owner chose that over user scripts and a format of our own. They get only what the person allowed, never files or the app's own pages.

## Traps

- WebKit refuses a whole blocking list for one rule it can't read, so `FilterList.swift` leaves out anything unusual.
- If the browser's window is in full screen, macOS gives WebKit's full screen window a desktop as soon as it shows, unless it has `.fullScreenAuxiliary` by then. That desktop then stays behind, empty and black.
- macOS can mark WebKit's full screen window with `NSWindow.StyleMask.fullScreen` by itself. Taking that mark away, or adding it, crashes the app.
- On a Mac, WebKit only asks if a page may know the location. The app has to find the place and hand it over, or the page waits forever. `Location.swift` does that, with functions of WebKit that are not public. Tabs can have different process pools, and each needs it.
- WebKit can hand over a response without a status or type. That is not a download.
- Some MP4 files look twice as long in Apple's player. `VideoRepair.swift` explains why.

## Testing

- There is no test suite for the Mac app in this repository. Build it, and test your change with a small program of your own in `mac/build/`, which git ignores.
- Use local pages, not real sites. Give each test app a new name and bundle ID: otherwise macOS may ask for the login password again and again.
- Don't show test windows on the owner's screen, and delete test programs after use.
- `History.shared` reads the real history file when it is first used. Set up a separate copy before that.
- YouTube often refuses a signed-out test app, so say clearly what you could not check.
