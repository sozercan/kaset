# Apple Music taste reference

Open `index.html` in a browser to view the canvas.

## Taste

```text
TASTE · Music for Mac
Source:   Music.app 1.7.2 on macOS 27.2.1, dark appearance, default accent; window captures at 2x · 2026-12-06
          Playing and light states read from the macOS 27 Music User Guide images (support.apple.com/guide/music).
          Type sizes cross-checked against Music.app/Contents/Resources/TextStyles.plist. Pieces are at 1x points.
          source.png is the reference: not committed, remove it before sharing.
Feels:    quiet charcoal, content first; colour comes from artwork and one system accent; controls are neutral grey
Rules:    - Ground #1e1e1e, sidebar and docked panels #252525, ink #ddd / #838383; hairlines #303030, never borders on cards
          - Accent is the system accent (#007aff default) on links, sidebar glyphs and toggles only; it never fills a button
          - Page title 34 bold, shelf head 17 bold, album title 28 bold over artist 28 regular in accent; list text 14
          - Header actions: 36 tall, white 8% fill (#2f2f2f): circle shuffle, 129 wide Play capsule, circle add
          - Lists: 46 rows, hairline from the title column to the edge; hover adds no fill, it reveals a gutter star
          - Player: floating 52 capsule, transport left, LCD centre, lyrics/queue/AirPlay/volume right; toggles tint glyph only
Swaps:    SF Pro → the system font stack: SF is licensed, and the stack renders it on Apple devices
Avoid:    brand-coloured filled buttons, row hover fills, floating glass cards over content, uppercase kind labels
```

## Canvas runtime

```text
Taste canvas runtime. Content lives in index.html as <template data-name> items; do not edit
this file to add, rename or restyle items. Plain script, no build, works from file://.

Item:  <template id="stable-id" data-name="Readable name" data-w="640" [data-h="400"] [data-x data-y]>
         <style>:host{…}</style> …markup…
       </template>
Script for an item (optional, in a script tag after the templates):
       taste.setup('stable-id', (root) => { …; return () => cleanup })
One item alone at 1:1 for screenshots: index.html?solo=stable-id
```
