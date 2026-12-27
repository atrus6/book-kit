# Book Kit

Procedural, VR-ready hardcover books for Godot 4.7. The book is built from real geometry: two beveled cover boards, a rounded spine, a cream page block, and individual sheets that curl through the spine. Each sheet carries a front and back page, so an open spread reads in the correct order.

![Screenshot](media/screenshot_reading.png)

## What is included

- **Procedural hardcover** with overhanging boards, a rounded spine, spine label, optional cover title, and subtle page-edge lines.
- **Eight shelf-ready palettes**: olive, rust, teal, navy, plum, mustard, cream, and sage.
- **Real page turns**: a closed-form curl, live page pool, cover hinge, click/drag and VR grip interaction.
- **EPUB import**: `.epub` files become `BookDocument` resources with title, author, language, cover texture, and paginated text.
- **Page rendering**: each live sheet renders a front and back page into one texture; text is measured before it is placed, so margins and page numbers stay inside the page.
- **Editor tools**: a Book Kit dock, a Create Book action, an Import EPUB action, and an `.epub` import plugin.
- **Demo scenes**: a clean studio book, a readable Alice in Wonderland studio, and a VR book on a table.

## Requirements

- Godot **4.7** or newer.
- No required third-party addons for the core book.
- The VR demo uses [Godot XR Development Kit](https://github.com/GodotVR/godot-xr-development-kit) for the hand models, XR startup, and optional whole-book grab point. The core book still loads without that addon.

## Quick start

1. Copy `addons/book_kit` into your project's `addons` folder.
2. Enable **Book Kit** in **Project Settings > Plugins**.
3. Open a 3D scene and use **Book Kit > Create Book** in the dock, or instance `addons/book_kit/core/book_instance.tscn`.
4. Assign a `BookStyleProfile` preset from `addons/book_kit/resources/presets/` to `style_profile`.
5. To add readable content, drag an `.epub` into the project. Godot imports it as a `BookDocument`; assign that resource to the book's `document` property. Alternatively, set `epub_path` to a project-relative `.epub` path and the book will parse it at runtime.

The studio demo opens by default:

```bash
godot4 --path .
```

Other demos:

```bash
godot4 --path . res://demo/reading_studio.tscn
godot4 --path . res://demo/vr_book.tscn
```

On the authors' Linux + SteamVR + Quest setup, launch Godot through Steam for OpenXR, or use:

```bash
./run_vr.sh demo/vr_book.tscn
```

## Book model

The book's local origin is the spine. Closed pages and the front cover lie toward `+X`; read pages and the opened cover lie toward `-X`. `Y` is stack height and `Z` is the page height.

- `open_amount` runs from `0` (closed) to `1` (fully open). The front cover pivots around the spine.
- `BookPagePool` keeps four live sheets: one on the read pile and three on the unread pile. The rest of the page block is represented by two resizable cream wedges.
- `BookPageTurnController` drives a single sheet from one side to the other and commits or cancels at the halfway point.
- `BookCoverController` does the same for the front cover.

## EPUB content

`.epub` import is handled by `BookEpubImportPlugin`. The parser reads `META-INF/container.xml`, the OPF manifest and spine, and each XHTML chapter. It extracts plain text, including headings, paragraphs, lists, entities, and image alt text. Inline images are not placed on pages in this version; the cover image is stored on the document for future cover art support.

Pagination is font- and page-size-aware. Pages are paired into sheets: sheet 0 holds pages 1 and 2, sheet 1 holds pages 3 and 4, and so on. A turned sheet therefore shows its back page on the left and the next sheet's front page on the right.

The sample `demo/sample_book.epub` is a short original text. `alice-in-wonderland.epub` is the Project Gutenberg edition and is used by the reading demo.

PDF is intentionally not imported in this version.

## API summary

| Class | Purpose |
| --- | --- |
| `BookInstance` | RigidBody3D book. Exposes `style_profile`, `document`, `epub_path`, `open_amount`, `pool`, `turn_controller`, and `cover_controller`. |
| `BookStyleProfile` | Size, binding, colors, spine label, cover title, page font, and page-edge settings. |
| `BookDocument` | Title, author, language, raw text or pre-paginated pages, and cover texture. |
| `BookEpubParser` | Static `parse(path)` returning a `BookDocument`. |
| `BookPaginator` | Static text pagination using the profile's font and page size. |
| `BookFlatscreenInteraction` | Mouse-drag cover and page interaction. |
| `BookXRInteraction` | Grip-based cover and page interaction for two XR controllers. |

## VR interaction

`BookXRInteraction` expects two `XRController3D` nodes. Grip near the fore-edge of the closed cover to open it. Once open, grip the fore-edge of the right page to turn forward, or the left page to turn back. Release commits or cancels at the halfway point.

The book also has an optional `GXDKGrabPoint` on the spine. If Godot XR Development Kit is installed, its pickup system can grab and move the whole book. The grab point is created dynamically, so the core addon has no hard dependency on GXDK.

## Style presets

The presets in `addons/book_kit/resources/presets/` are the quickest way to match the reference shelf. Each preset changes only the cover color, label color, and paper tone; the geometry stays the same, so a shelf can mix colors without extra assets.

To make a custom preset, duplicate one of the `.tres` files and edit `BookStyleProfile`. The important fields are:

- `base_color` — cover and spine color.
- `spine_label_color`, `spine_label_text`, `spine_label_width_mm`, `spine_label_height_mm`.
- `title_text`, `show_cover_title`, `foil_color`.
- `page_color`, `page_edge_color`, `page_font`, `page_font_size`, `page_margin_mm`.
- `page_count`, `paper_thickness_mm`, `board_thickness_mm`, `cover_overhang_mm`, `cover_bevel_mm`, `spine_bulge_mm`.

## Tests and packaging

```bash
godot4 --headless --path . --script res://tests/run_tests.gd
python3 tools/package_addon.py
```

The packaging script writes `dist/book_kit-1.0.0.zip` containing the addon, its README, license, changelog, and architecture notes.

## Limitations

- EPUB import is text-first; inline images, tables, and complex EPUB layout are not rendered.
- PDF import is not supported.
- The page pool renders four live sheets; the rest of the book is a pair of solid wedges. This is the intended performance tradeoff for mobile/VR.
- The VR interaction is covered by scripted tests with simulated hand poses; it hasn't been tuned on every headset.


## License

MIT, see [LICENSE](LICENSE). Made by Bearsif Industries.
