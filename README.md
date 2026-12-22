# monodict.koplugin

A [KOReader](https://github.com/koreader/koreader) plugin for reading Japanese. Look up words in your JP-JP (国語) dictionaries, step through the page word by word with a bottom bar, and use the same ◀ ▶ arrows inside the dictionary window to move through a definition and quickly look up any word in your JP-EN dictionaries. Works with horizontal and vertical text.

<img src="wordbar.jpg" width="400" alt="A JMdict entry open on top of a JP-JP dictionary window, with the ◀ 辞書 ▶ row at the bottom">


https://github.com/user-attachments/assets/6b563f27-b75f-42f6-9429-7f558818b566](https://private-user-images.githubusercontent.com/282882870/752409274-52bc5e1d-dfa5-4c57-b7ef-34178135f050.mp4?jwt=eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.eyJpc3MiOiJnaXRodWIuY29tIiwiYXVkIjoicmF3LmdpdGh1YnVzZXJjb250ZW50LmNvbSIsImtleSI6ImtleTUiLCJleHAiOjE3OTc5MDU1MDIsIm5iZiI6MTc5NzkwNTIwMiwicGF0aCI6Ii8yODI4ODI4NzAvNzUyNDA5Mjc0LTUyYmM1ZTFkLWRmYTUtNGM1Ny1iN2VmLTM0MTc4MTM1ZjA1MC5tcDQ_WC1BbXotQWxnb3JpdGhtPUFXUzQtSE1BQy1TSEEyNTYmWC1BbXotQ3JlZGVudGlhbD1BS0lBVkNPRFlMU0E1M1BRSzRaQSUyRjIwMjYxMjIyJTJGdXMtZWFzdC0xJTJGczMlMkZhd3M0X3JlcXVlc3QmWC1BbXotRGF0ZT0yMDI2MTIyMlQwMjA2NDJaJlgtQW16LUV4cGlyZXM9MzAwJlgtQW16LVNpZ25hdHVyZT03Mjk1M2EzM2U1MGFkMzgzYzdmY2ZkMmQwZmJkOTJjZDI4NDM1NTljZDNiM2UyMGMxYWEyNWMyZDhlYTJjOWZiJlgtQW16LVNpZ25lZEhlYWRlcnM9aG9zdCZyZXNwb25zZS1jb250ZW50LXR5cGU9dmlkZW8lMkZtcDQifQ.owrGECdxidKVZzXbJiwkxUFU1e7PmNfjTBay1GlOq28

## What it does

- **Monolingual first.** Looking up a Japanese word in the book uses the JP-JP (国語) dictionaries you chose.
- **JP-EN from inside the definition.** Words you look up from an open dictionary window use your JP-EN dictionaries. The JP-JP window stays open underneath, so closing the JP-EN window puts you right back.
- **Word bar.** In Japanese books the status bar is replaced by a bar with a long **◀**, a **辞書** button in the middle and a long **▶**. The current word is highlighted, **▶** moves to the next word, and **辞書** looks it up.
- **Word-by-word reading inside definitions.** The dictionary window gets the same **◀ 辞書 ▶** row, so you can step through a definition, find a word you don't know, and look it up in JP-EN.
- **Horizontal and vertical text.** The bar follows the reading direction in vertical books (see [Vertical text](#vertical-text)).
- **Japanese books only.** English, Chinese and Korean books are left alone and use KOReader's normal dictionaries.

## Using it

| Where | Action | What happens |
|---|---|---|
| Book, word bar | Tap **▶** / **◀** | Highlight the next / previous word (turns the page when needed) |
| Book, word bar | Tap **辞書** | Look the highlighted word up in your 国語 dictionaries |
| Book, word bar | Long-press **辞書** | Look it up in your JP-EN dictionaries instead |
| Book | Long-press a word, as usual | 国語 dictionaries |
| Dictionary window | Tap **▶** / **◀** | Highlight the next / previous word in the definition (scrolls at the edge) |
| Dictionary window | Tap **辞書** | Look the highlighted word up in your JP-EN dictionaries, on top of the current window |
| Dictionary window | Long-press **辞書** | Look it up in your 国語 dictionaries instead |
| Dictionary window | Long-press a word, as usual | JP-EN dictionaries |
| Dictionary window | Close button | Closes only the top window; tapping outside the window does nothing |

KOReader's own long-press on **Close** still closes every open window at once.

## Install

1. Download `monodict.koplugin.zip` from the [Releases](../../releases) page and unzip it.
2. Copy the `monodict.koplugin` folder into KOReader's `plugins` folder (`koreader/plugins/`).
3. Restart KOReader.

The folder must be named exactly `monodict.koplugin`. If you use GitHub's green **Code → Download ZIP** button instead, rename the extracted folder from `monodict.koplugin-main` to `monodict.koplugin`.

## Set it up

1. Put your dictionaries in KOReader's dictionary folder (`koreader/data/dict`). They must be **StarDict** dictionaries; Yomitan/Yomichan ZIPs need converting first.
2. Turn on KOReader's built-in **Japanese support** plugin so conjugated words (食べた, 読んで…) are found under their dictionary form.
3. Open the top menu, go to the **search** (magnifier) tab and choose **Monolingual dictionary**.
4. Tick your 国語 dictionaries under **From the book (国語 dictionaries)**.
5. Tick your JP-EN dictionaries under **Inside the dictionary (JP-EN dictionaries)**.

If a set has no dictionaries ticked, lookups fall back to KOReader's normal dictionary behaviour.

## Settings

All settings are in **Monolingual dictionary** in the menu.

| Setting | Default | What it does |
|---|---|---|
| Enabled | on | Turns the whole plugin on or off |
| Word bar in Japanese books | on | Shows the bottom bar instead of the status bar |
| Word bar skips particles (は, を, に…) | off | Steps over single particles so ▶ lands on content words |
| From the book (国語 dictionaries) | none | Dictionaries used for lookups from the book |
| Inside the dictionary (JP-EN dictionaries) | none | Dictionaries used for lookups from inside a dictionary window |
| If nothing is found, try the other set | off | When a lookup has no result, try the other set of dictionaries |
| Write timing log (koreader/monodict-timing.txt) | on | Writes a small log of how long opening a book takes (it caps itself at about 30 KB) |

## Books it works with

- **EPUB, TXT, HTML and other reflowable books.** The word bar works in these.
- **PDFs with selectable text,** horizontal or vertical columns. Set the zoom to **fit page**, or the highlighted word can end up off screen. Scanned PDFs and manga have no text to read and don't work.
- **Japanese only.** A book is treated as Japanese when its language is `ja`, or, if it has no language label, when it contains plenty of kana. Books labelled Chinese or Korean are skipped. The answer is remembered per book, so later opens are as fast as KOReader's normal saved layout.

## Vertical text

For vertical books on the [tategumi fork](https://github.com/leecming82/koreader-tategumi) of KOReader, the highlight is a line beside the word instead of underneath, and the bar buttons follow right-to-left reading: **◀ goes to the next word** and **▶ goes back**. Horizontal books are unchanged.

## How words are picked

Japanese has no spaces, so the word bar takes the **longest match** from your selected dictionaries' index files, with conjugations undone by KOReader's Japanese support plugin. Katakana runs that aren't in any dictionary (names, loan words) are kept in one piece; anything else is stepped one character at a time. Index files are read directly, which is much faster than asking the dictionary program about each word; if a dictionary's index is compressed, a slower search is used instead.

## Good to know

- The word bar takes over taps at the bottom edge of the screen, so tapping there presses the bar's buttons instead of opening the bottom menu.
- While the plugin is on, switching dictionary presets with a gesture does not change which dictionaries Japanese words use. KOReader's **Search with preset** is still respected.
- Splitting kana-heavy phrases can sometimes go wrong, because the plugin only knows what your dictionaries contain.
- The first time you step through words, the plugin loads your dictionaries' word lists. Very large dictionaries can take a few seconds once per book.

## Status

Tested on desktop builds of KOReader 2026.07.1 and 2026.03, and on a Kindle with horizontal Japanese text. It has **not** yet been tested with vertical text on the tategumi fork, so expect rough edges there. If something breaks, please open an issue and include the error from `koreader/crash.log`, and `koreader/monodict-timing.txt` if the problem is slow opening.

## Files

| File | Purpose |
|---|---|
| `main.lua` | Plugin entry: lookup rules, dictionary-window buttons, menu |
| `wordbar.lua` | The bottom bar, word highlighting and book detection |
| `popupnav.lua` | Word stepping inside dictionary windows |
| `segment.lua` | Splitting Japanese text into words using dictionary indexes |
| `_meta.lua` | Plugin name and description |

## Credits

The screenshot and video show text from 羅生門 by Akutagawa Ryunosuke (public domain) 
## License

See the [LICENSE](LICENSE) file.
