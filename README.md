# Simple Browser

A small web browser for the Mac: windows with tabs, an address bar, history, and back, forward and reload.
It is a native Mac app, written in Swift. Pages are drawn by WebKit, the engine behind Safari.

## Build and open

You need macOS 14 or newer and Apple's command line tools (`xcode-select --install`).

```sh
git clone https://github.com/soujash-mandal/simple-browser.git
cd simple-browser
mac/build.sh
open "mac/build/Simple Browser.app"
```

It starts empty. Type a web address, such as `example.com`, or words to search for, and press Return. Searches go to [DuckDuckGo](https://duckduckgo.com), unless you choose Google, Bing or Brave Search in Settings. The logo of the one you use shows in the address bar when what you type is a search. An empty tab shows your own shortcuts, up to 12. Click **Add Shortcut** to add a site or a folder, such as Social or Shopping, drag one to move it, and use its three dots to edit or remove it. Folders are large cards below the sites, as in the App Library of an iPhone. Click one of the large icons on it to open that site, or anywhere else on it to open the folder on a piece of glass, with up to 12 sites. Click beside it or press Esc to close it. What is under the mouse grows a little, and gives way when you press it. With Reduce Motion on in macOS, only its colour changes. Where the window has no room for the cards, folders are as small as a site. Drag a site onto a folder to put it in, or off the glass to take it out. A shortcut has the large icon that its site has for phones, from your next visit on. Until then it has the small one, or the first letter of its name if you haven't been there. Nothing is added by itself. The house in the top bar brings you back there from any page, and starts it afresh if you are there already. A speaker on a tab shows that it is playing sound. Click it to mute the tab, and again for the sound. With many tabs only their icons show, and when those don't fit either, scroll over them to see the rest.

| Shortcut | Action |
| --- | --- |
| Cmd+N | New window |
| Cmd+T | New tab |
| Cmd+click or middle click | Open a link, or the video of a card, in a new tab behind this one |
| Cmd+Shift+click | The same, and go to the new tab |
| Cmd+W | Close tab, or all the selected ones |
| Shift+click on a tab | Select all tabs from the current one to that one. Close one of them, or right-click it, to close them all |
| Cmd+click on a tab | Add it to the selected ones, or leave it out |
| Cmd+Option+Right and Cmd+Option+Left, or Ctrl+Tab and Ctrl+Shift+Tab | Next and previous tab |
| Cmd+1 to Cmd+8 | Go to that tab, Cmd+9 to the last one |
| Cmd+Shift+T | Open the last closed tab or window again |
| Option+T | Go to an open tab of any window |
| Cmd+Shift+H | Home |
| Cmd+L | Address bar |
| Cmd+Return in the address bar | Open or search in a new tab |
| Cmd+R | Reload |
| Cmd+[ and Cmd+] | Back and forward |
| Cmd+Y | History |
| Cmd+J | Collections |
| Cmd+D | Save the page to Collections and choose its folders |
| Cmd+Shift+D | Bookmark the page, or remove its bookmark |
| Cmd+Shift+B | Hide or show the bookmarks bar |
| Cmd+, | Settings |
| Cmd+Plus, Cmd+Minus and Cmd+0 | Make the page larger, smaller or its usual size |
| Cmd+Shift+C | Copy the page for an AI chat |
| Ctrl+Cmd+F | Full screen |
| Option+> and Option+< | Play the video faster or slower |
| Option+0 | Normal video speed |
| Option+P | Float the video on top, or put it back |
| Option+D | Show the qualities to download, or save the one chosen in Settings |

The button with three dots at the top right has most of these in a menu, and opens the folder with your downloads.

## Finding and reopening tabs

**Option+T** finds an open tab. Return alone takes you back to the tab you came from. Type some words of a name or address to find another, also in your other windows, and choose with the arrow keys or a click. Option+T again leaves the search. With the tabs at the left or right, it is the search above the tabs. With the tabs at the top or bottom, it is a list over the page, with the ones you used last first.

**Cmd+Shift+T** opens the tab you closed last, in its old place and with its pages to go back to. Press it again for the one before. A window that you closed comes back with all its tabs. **Recently Closed** has the last ten, in the menu with three dots, in the History menu, and below the tabs when they are at the left or right. They are kept only until you quit the app or clear the history.

With the tabs at the left or right, a tab with a video or music also has buttons under the mouse, which work without going to the tab: play it from the start, play or pause, and go to the next one. Next shows only where the site has one, as YouTube does. On a narrow tab, play from the start goes first, and then next.

## Settings

**Cmd+,** opens the settings in a tab of their own, at `simple-browser://settings`. It is a board of tiles that show how the browser is set now, and you can change or clear things there. It also shows some facts:

- **Ads:** the sites where ads are shown, and how old the list of ads is.
- **Collections:** how many pages and folders you have.
- **Video tools:** if yt-dlp and ffmpeg, which downloads need, are on this Mac. If not, it has the command to install them.
- **Downloads:** how much space they use, and which sites use the most.
- **History:** how many pages it has, and a bar for each of the last seven days. Only the last visit to a page is kept, so each page counts once, on the day you last saw it.

And these can be set there. Until you change them, the browser works as it always did:

- **App opens with:** an empty tab, or your last tabs. Those are kept in a private file on your Mac when you quit, and only from the last window if you close the windows one by one. The file goes when the app opens again, when you turn this off, and when you clear the history.
- **Page size:** 90%, 100% or 125% for new tabs. Cmd+0 goes back to it. Pages that are open keep their size.
- **Video downloads:** ask each time, or save **Best for Mac**, **1080p** or **Sound Only** at once. If a video has no 1080p, you get the next one below it, or the smallest if all are larger. If there is no sound to save, the list shows.
- **Bookmarks bar:** the same as Cmd+Shift+B.
- **Sites that may open tabs:** the ones you allowed with **Open** (see [Ads](#ads)). **Stop** takes that back.
- **Site permissions:** what you allowed or blocked for each site (see [Site permissions](#site-permissions)). **Change** allows it, blocks it, or makes the site ask again.
- **Tabs:** at the top, bottom, left or right of the window. All windows change at once. Away from the top, the address bar moves up beside the window buttons. At a side, the page has round corners, and the tabs are below each other on a piece of glass of their own, with **New Tab** under the last one, and with many of them you scroll. The search above them shows only the tabs with your words in their name or address. Return goes to the first one, and Esc shows all again. Drag the edge between the tabs and the page to make them wider or narrower, and double-click it for the first width. The tabs, the address bar and the bookmarks take on the colour at the top of the page, without a line between them. At a side, that piece of glass has the site's main colour instead, such as that of its buttons or its icon. The theme stays the same on every site: a colour that is too light for the dark theme gets darker, and one that is too dark for the light theme gets lighter. On a white page, the bars keep the dark theme's own colour. Only that piece of glass may be a deep colour with light names in the light theme too, such as red, which would turn pink otherwise.
- **Ambient Mode:** how much of a site's colour the tabs and the bars take on, from 0% to 100%. All windows change while you move the slider. At 0% they keep the colour of the theme.
- **Accent colour:** blue, green, orange, pink or graphite, in the Theme tile. It is the colour of what is chosen, switched on or under way.
- **New tab:** the background of an empty tab. **Plain**, **Glow** in the accent colour, or **Dusk**, which is dark in both themes.

## Site permissions

A site has to ask before it can use your location, camera or microphone. Choose **Allow** or **Block**, and the browser remembers it for that site. Closing the tab instead says no only this once.
To change it later, click the two switches at the start of the address bar, or use the tile in Settings for any site. **Site Settings…** under those switches opens a page with only that site's settings, in a tab of its own. It also clears the site's cookies and data. **Site Permissions** in the menu with three dots has the same choices. Blocking stops a camera or microphone that is in use. For the location, reload the page.
Something from another site inside a page can only ask if the page lets it, and then it asks in the name of the page's site.

macOS asks too, the first time that any site wants one of these, and it may ask again after an update of the app. For the camera and microphone, it asks before the browser does. If you said no to macOS, no site gets it until you turn it on in System Settings, under Privacy & Security.
Clearing all history also clears these answers.

The panel under the two switches also says if the connection is secure, which means that the page and everything in it came encrypted. **Clear Cookies and Site Data** there signs you out of that site only. It asks first.

## Theme

**Theme** in the menu with three dots, or in the View menu, makes the browser light or dark. **Same as Mac**, which it starts with, follows the setting of your Mac.
Sites that have a light and a dark look follow it too. The video player is always dark.

## Updates

The menu with three dots shows the app's version at the bottom. When a newer build is there, an **Update** button in the accent colour shows at the top right, joined with the three dots, and **Update to** its version is the first thing in the menu.
It restarts the app and brings back your windows and tabs. Text that you typed on a page may be lost. While something is downloading, it waits until that is done.
The app looks only at its own place on your Mac, not at GitHub.

## History and suggestions

**Cmd+Y** shows the pages you have visited in a tab of its own, at `simple-browser://history`.
The address bar shows a short address, such as `youtube.com`. Click it to see and copy the whole one. It suggests pages you have visited. Suggestions come only from your own history, and what you type is not sent anywhere until you press Return. Text that is not an address then goes to your search engine: DuckDuckGo, unless you changed it in Settings.
The last 10,000 pages are kept in one file on your Mac, `~/Library/Application Support/Simple Browser/history.json`.
The icons of those sites (at most 1,000, with a large one too for a site in your shortcuts) are kept next to it, in `icons`, and go when a site's last page is removed.
You can remove single pages on the history page, or everything with **Clear History**. Cookies stay, so you stay signed in to sites.
In Settings you can also clear only the last hour or today. That removes the pages you last visited in that time, also if you had been there earlier, as only the last visit is kept.

## Moving between pages

A page just appears. Some sites, such as YouTube, slide or fade from one page to the next, and the app skips that on every site. Swiping back or forward with two fingers still moves the page along with your fingers.

A video that goes full screen also fills the screen at once, without sliding to a desktop of its own. It closes with Esc, and the page is back right away. It also closes when you open another tab.

If a page can't be opened, Back returns to the page you were on. If a page crashes, it loads again by itself. If it crashes twice within half a minute, or came from a form, it waits for you to reload it.

Email links open in your mail app. For a link to any other app, such as Zoom, the browser asks first.

## Ads

Ads are blocked on every site, with WebKit's own blocker and [EasyList](https://easylist.to), a public list of where ads come from.
The app downloads the list from easylist.to when it first opens and again every three days. It does the same with a second list, from GitHub (see below). No information about the pages you visit is sent.
On YouTube, a small script also takes the ads out of the videos. YouTube changes often, so an ad may get through from time to time.

A page can't send you to a site that is known to be there only for ads, in the same tab or a new one. A short note says so, and you can still type the address yourself.
The app knows these sites from EasyList and from [HaGeZi's Pop-Up Ads](https://github.com/hagezi/dns-blocklists), a public list that it downloads from GitHub. New ad sites appear every day, so some still get through.

A page also can't open a new tab to another site unless you clicked a link that you can see. A note says which site it was, and **Open** opens it and lets that page do so from then on, until you clear all history or stop it in Settings.
Windows to sign in or pay with well-known services, such as Google and PayPal, still open by themselves.

If a site doesn't work, turn off **View > Block Ads on This Site**. That is remembered for the site.

## Extensions

Extensions made for Chrome or Safari work here too. They need macOS 15.4 or newer. Click the puzzle piece in the top bar, then **Find Extensions**, to open the Chrome Web Store. On an extension's page there, click **Add to Simple Browser**. **Add From a File…**, on the extensions page, takes an extension's folder, the one with `manifest.json` in it, or its ZIP file. The app first says which sites the extension can read and change, and what else it can do. Add only extensions that you trust.

- Its button shows beside the address. The puzzle piece has a list of all of them, also those without room in a narrow window. The menu with three dots has the same list, under **Extensions**. What an extension adds to the right-click menu shows there too.
- **Manage Extensions**, under the puzzle piece, shows them in a tab of their own, at `simple-browser://extensions`, with what each one is and where it works. There you can turn an extension off, open its options, or remove it with all that it saved. Pages that are open change when you reload them. Turning it off also closes its own tabs, and turning it on again can take a few seconds.
- If an extension later wants to do more than you allowed, the app asks.

WebKit doesn't have everything that Chrome has, so some extensions work only in part or not at all. Keyboard shortcuts of extensions, and extensions that need another app on your Mac, don't work. The app doesn't update extensions: to update one, remove it and add it again.
The app keeps its own copy of each extension, in `~/Library/Application Support/Simple Browser/plugins`.

## Video tools

Two buttons are for the video of a page. They are beside each other, to the right of the address bar. The one with a play symbol has the speed and the floating video, and is grey while there is no video. The one with an arrow has the download, and is grey while there is nothing to download:

- **Speed:** from 0.25× to 3×. It stays for the next videos on the same page.
- **Float on Top:** a small window that stays above other tabs and apps.
- **Download:** shows the qualities that the video has, with their sizes. Click one to save it as MP4, or **Sound only** as M4A. **Best for Mac** marks the largest one that plays in every Mac app: larger ones may not open in QuickTime. If you chose a quality in Settings, that one is saved without the list. **Replace Quality** still shows it.

You can close the panel while a video is being saved. The panel shows how long it still takes, and the arrow button how far it is, then a green tick, or an orange dot if it didn't work.
The tick stays on pages whose video is on your Mac. The panel then plays the video, shows it in Finder or replaces its quality, and doesn't download it a second time.

The shortcuts work in the panels, and after you click the page, but not while you type. They do nothing on a page without a video. Option+D doesn't work while the video fills the screen.

Downloads need [yt-dlp](https://github.com/yt-dlp/yt-dlp) and ffmpeg: `brew install yt-dlp ffmpeg`. It works on the sites that yt-dlp knows, and on most others by the video's own address. Live and copy-protected videos can't be saved.
yt-dlp gets the addresses of the page and its video, but not your sign-ins, so videos that need an account can't be saved either.
Save only videos that you have the right to save.

## Bookmarks

Click the bookmark button to the left of the address bar to keep a page in the bar below it. Click it again to remove it. In a narrow window, it is in the menu with three dots. The bar is one plain list, without folders, and shows in every tab as soon as you have a bookmark. **Cmd+Shift+B** hides it in every window, and shows it again.

Drag a bookmark to put it somewhere else in the bar. Click it to open the page, or Cmd+click to open it in a new tab. Right-click it to rename or remove it. With many bookmarks the names get shorter, and those that don't fit are behind the arrows at the end. The list is kept in a file on this Mac.

## Collections

Collections have the pages you saved, by site and in your own folders, with the videos you downloaded. **Cmd+J**, or **Collections** in the View menu, shows them in a tab of their own, at `simple-browser://collections`. Each time opens one more tab, so you can have several folders or sites open.

- **Save a page:** click the plus in a circle beside the Collections button, or press Cmd+D. The page is saved, and you can tick the folders it belongs in or type the name of a new one. If you pick none, it is still saved under its site. For a saved page it is a green check mark: click that to change its folders or remove it. A video that you download is saved with its page.
- **All Sites:** the list of your sites starts out hidden. Click **All Sites** to show or hide it. It is hidden again in each new Collections tab.
- **Go to a site's collection:** the button with the stack beside the menu, on a site that has one. Anywhere else it opens Collections.
- **Folders:** **New Folder** at the bottom of the list asks for a name and makes one. Choose one to see its pages, by site, under its name. A page can be in many folders, and a folder can have pages from many sites. So one video can be in both Music and Movies, and another from the same site only in Education. **Folders** in a card's menu changes them later. Drag a site onto a folder, or use **Add to Folder** in its menu, to add all you saved from it so far. **Add Site** in a folder's menu saves an address there.
- **Removing:** in a folder, **Remove from** or the Delete key takes a page out of that folder only. **Delete** in its menu removes it everywhere. Deleting a folder keeps its pages. Folders only sort: a video is one file, however many folders it is in.
- **Cards:** click one to play its video, or to open the page in a new tab if there is no video. **Open in New Tab**, or Cmd+click, always opens the page. The three dots have the rest: **Replace Quality**, **Show in Finder**, **Delete** and more. A video that isn't downloaded has a **Download** button.

**Replace Quality** saves the new file first. Only then does the old one go to the Trash. Deleting also moves files to the Trash, and you can undo it for a few seconds.

Everything you download is saved in `Movies/Simple Browser`, in one folder for each site, such as `youtube.com`. **Downloads** in the menu with three dots opens it. Videos and sounds also show in your collections, other files only in the folder. This includes **Download Image** and **Download Linked File** when you right-click. You can also remove the files in Finder: the link stays.
Some sites send videos in a way that makes them look twice as long. The browser corrects that after the download, and for older videos when it first shows them. Nothing is lost: the picture and sound stay the same, and the old file goes to the Trash.
The links and folders are kept on your Mac, in `~/Library/Application Support/Simple Browser/collections.json`, with small pictures in a folder beside it. When you save a page, the browser gets its picture once, without your cookies. If a video's page has none of its own, the card shows a frame of the video. **Clear History** keeps your collections.

Each video goes on from where you stopped it. The line on its picture shows how far that is. **Clear History** forgets that place. Back or Esc returns to the cards.

Point at the line to see a small picture of that place, and click to go there.
Click the video to pause it, and double-click to fill the screen. The controls go away while it plays and the mouse rests. These keys work in the player:

| Key | |
| --- | --- |
| Space or K | Play or pause |
| Left and Right | 5 seconds back or forward |
| J and L | 10 seconds back or forward |
| 0 to 9 | Go to that tenth of the video |
| Up and Down | Volume |
| M | Mute |
| F | Full screen, or back |
| Option+> and Option+<, Option+0 | Faster, slower, normal speed |
| Option+P | Float on top, or put it back |
| Esc | Leave full screen, then go back to the cards |

## Copy for AI

**Cmd+Shift+C**, or **Copy Page for AI** in the menu with three dots, puts a short text description of the current tab on the clipboard, to paste into any AI chat instead of a screenshot.
It has the page's title and address, the last thing you clicked, any text you selected, and what is on screen.

Text typed into fields is left out, as are sign-in tokens in addresses. Anything else on the page is included, so check it before you share it.
Pictures are described only by their labels, and the contents of embedded pages (iframes) are not included.

## Limits

- Tabs are not kept when you quit, only when you update, unless you choose **My last tabs** in Settings. They are not kept if the app crashes.
- Closing the last window quits the app and stops any downloads.
- Links that ask for a new window open in a new tab. Pages can't open one without a click.
- Sites can use the location only on macOS 27 or newer. They can't send notifications.
- The app is not signed by a registered developer, so build it yourself rather than passing the app on.
