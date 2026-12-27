# Book Kit architecture

## Coordinates

The book's local origin is the spine. `+X` points toward the unread stack and the closed front cover, `-X` toward the read stack, `Y` is stack height, and `Z` is page height.

## Cover

`BookInstance` builds two beveled boards and a rounded spine. The back board is fixed. The front board is parented to `CoverFrontPivot` and rotates around the spine by `PI * open_amount`. The open cover rests on the table with its top surface at `board_thickness`; read pages stack above it.

`BookGenerator.build_beveled_box_mesh` creates the boards and wedges. `BookGenerator.build_spine_mesh` extrudes a curved profile along `Z`, shrinking its bulge as the cover opens.

## Pages

A physical sheet has a front and a back page. `BookPagePool` keeps four live sheets:

- offset `-1`: top of the read pile
- offsets `0..2`: the active page and two unread pages

Each `BookPage` is a `Node3D` with a cloth grid mesh. `BookPage` turns progress into a closed-form curl: every row rotates around the spine by `PI * progress`, with an edge bulge that peaks halfway through the turn. There is no iterative solver.

`BookPagePool` maps every visible sheet to a `BookPageRenderer`. The renderer creates a 2x-page-width `SubViewport` with a front label, a back label, and page numbers. One Renderer per live sheet means only four textures are live at once. The page shader samples the left or right half depending on `FRONT_FACING`, flips the back page's U coordinate, and mixes the text over the paper color.

`BookPageTurnController` receives a book-local point from either `BookFlatscreenInteraction` or `BookXRInteraction`. It estimates progress from the point's `X`, moves the sheet's height between the two stacks, and calls `BookPage.drive_toward`. On release it settles to whichever side is closer, then advances or retreats the pool.

## Cover interaction

`BookCoverController` uses the same begin/pose/end pattern as page turns. `open_amount` is `0.5 - x / (2 * page_width)`, so dragging the fore-edge across the spine maps directly onto the hinge angle.

## EPUB pipeline

1. `BookEpubParser` opens the EPUB with `ZIPReader`.
2. It reads `META-INF/container.xml` to find the OPF package.
3. It parses the OPF metadata, manifest, spine, and cover reference.
4. It extracts plain text from each XHTML spine item.
5. `BookPaginator` wraps words using `Font.get_string_size` and splits the wrapped lines by the page's usable height.
6. `BookDocument.get_paginated_pages(profile)` caches the result only through the returned array; the book duplicates its style profile if the document's page count differs from the preset.

The `.epub` import plugin saves the parsed `BookDocument` as a Godot `Resource`. At runtime, `epub_path` can also parse an EPUB directly without the import cache.
