# ksTFL 0.12.6

* `define_cols(colWidth = ...)` accepts fixed widths in millimeters and
  points, such as `"18mm"` and `"30pt"`. Percentage widths use the space
  left after fixed-width columns are placed.

# ksTFL 0.12.5

## Output you can trust

* The package now tells you when something is wrong instead of staying
  quiet. If a saved report's data goes missing or was edited into an
  inconsistent state, rendering stops with a clear error — the affected
  table no longer disappears from the document unnoticed.
* Documents are valid Word files in cases where Word previously offered to
  "repair" them or showed broken images: photos saved as .jpg or .JPG, a
  missing image among several, and stray special characters in text are all
  handled correctly now.
* Merging cells across a hidden column keeps every value and the full row
  width; previously text could silently vanish.
* Very large numbers with integer formats print correctly (they used to
  show as nonsense negative values).
* Photos with big embedded previews keep their true proportions in
  "fitKeepAR" mode instead of being stretched.
* Subtitle group labels (#ByGroup...) can no longer freeze the render or
  garble each other.
* An empty emphasized phrase like "<b></b>" shows as empty rather than as
  literal tag text; templates that only style figures now actually apply
  those styles.
* A failed render no longer leaves a half-written .docx at the destination;
  an interrupted save_report() no longer leaves partial files in the meta
  directory.
* Table layout is identical on different machines even when several font
  files claim the same name.
* Some guard messages (for example using firstOfBlock with several columns)
  now report the real problem instead of an internal complaint.

# ksTFL 0.12.0

## Figures

* Figure device default is now `"cairo"`: `create_figure()` renders ggplot
  objects as paths-only SVG via \pkg{Cairo}, which embeds correctly in
  Microsoft Word. The device falls back cairo -> svg -> png with a one-time
  warning when a backend is unavailable, so builds never break; an explicit
  `figureDevice = "svg"` (text-SVG) warns once about Word mis-rendering.
* New `figureScaleMode = "fitKeepAR"`: the embedded image's intrinsic aspect
  ratio is read from its header (PNG IHDR, JPEG SOFn, SVG width/height or
  viewBox) and the picture is fitted into the page body area without
  distortion. `figureWidth`/`figureHeight` are ignored in this mode (warning).
  Unreadable headers fall back to the fitWidth behavior with a warning.
* Renderer warns once per session when `fixed` mode stretches a source image
  whose aspect clearly differs from the final box.

## Documentation and test suite

* Roxygen blocks across the package were corrected and expanded; the package
  site articles (vignettes) were revised to match verified behavior.
* Test suite upgraded: new behavioral/e2e/regression files (validation errors,
  actions render, order semantics, DOCX structure/semantics, meta lifecycle,
  templates/fonts/atoms, condition helpers, stubOrder direction, Cairo device)
  pin previously unpinned behavior.

## Templates (silent keys became effective)

* `tableStyle.header.row.row_height` / `tableStyle.body.row.row_height` are
  now applied as the row height (spec-level `row_h*` styles and structural
  rows still take precedence; the bundled `"auto"` keeps measured heights).
* `tableStyle.cellDefaults.vertical_alignment` is now applied as the
  lowest-precedence cell vertical alignment.
* Bare numeric `font_size` in template JSON is interpreted as points
  (it was silently ignored before). Malformed strings still error.

## Pagination / footnotes

* `footnotePlace = "doc_footer"` now keeps the footnote even without
  `add_footer()` — the Word footer part is created automatically.
* `write_doc()` page-count message subtracts continuousSection seams, so the
  printed number matches the rendered document for short joined content.

## Validation and actions

* `set_document(footnotePlace = ...)` validates the value (previously typos
  silently fell back to `"repeated"`).
* `c_glue()` with both `glue_col` and `text` now warns inside the DSL
  (`compute_cols()`); precedence is unchanged — `glue_col` wins.

## Template paths

* A relative `docTemplate` stored in a spec is resolved against the render
  cwd first and then retried against the saved spec directory — replaying a
  report from another folder no longer falls back to `Default`.

# ksTFL 0.11.9

* Minor code clean-up 
* Documentation updates

# ksTFL 0.11.8

## Pagination fixes

* Fixed `isContinues` pagination logic to act as master switch for continuous tables.
* Fixed LastPage footnote placement in column-break tables (no longer appears on every segment).
* Corrected page layout and title/subtitle visibility for tables with both `isContinues` and `isColBreak`.

## Actions and hidden columns

* Fixed action deduplication and stacking for hidden columns.
* Fixed `c_addrow()` merge span calculation with hidden columns.


# ksTFL 0.11.7

## Parallel spec processing

* Renderer Phase 3 (Resolve → Model → Measure → Paginate) now executes
  per-spec tasks in parallel using C++ `std::future` and `std::counting_semaphore`.
* Each worker thread creates its own `FontCache` and `TextMeasurer`; Phase 4
  (DOCX assembly) remains single-threaded and sequential.
* Verbose logging is suppressed on worker threads to avoid unsafe Rcpp I/O.

## Vendor fix: nlohmann/json macOS warnings

* Patched vendored `nlohmann/json.hpp` 3.12.0 to eliminate
  `char_traits<unsigned char>` deprecation warnings on macOS (Apple Clang 21+).
* The `output_adapter` ostream constructor is now a constrained member template
  (`requires` clause on `C`) so `std::basic_ostream<uint8_t>` is never
  instantiated as a dependent type during class template instantiation.
* Binary-format overloads (`to_cbor`, `to_msgpack`, `to_ubjson`, `to_bjdata`,
  `to_bson`) now explicitly pass `StringType = std::vector<std::uint8_t>`,
  preventing `std::basic_string<uint8_t>` default-argument evaluation.

# ksTFL 0.11.6

## Sequential action execution 

* Actions in `compute_cols()` now execute sequentially with
  `c_glue()` modifications visible to subsequent `c_addrow()` calls.
* Added `seq` field to all row actions for ordered execution tracking.
* R: `.finalize_compute_cols()` assigns sequence numbers to actions.
* C++: `apply_style_rows()` sorts actions by `seq` and executes sequentially.
* C++: `build_addrow_synthetic()` now accepts `current_row` parameter to access
  glued values.
* Fixed `c_addrow('below')` to snapshot row state at action position instead of
  using final row state.
* Added 6 integration tests verifying stackable behavior.

## Default missings change 

* Default `missings` value changed from `"NA"` to `""` (empty string).
* Missing values now render as empty cells by default instead of showing "NA".
* Updated documentation in `tfl_set_options()` and related functions.

# ksTFL 0.11.5

## Pagination and footnotes

* Fixed `footnotePlace = "last_page"` pagination when templates allow row
  breaks (`allow_row_break_across_pages = true`): the paginator now skips
  deterministic LastPage reshuffling in row-break mode and keeps a single
  logical table flow.
* In deterministic mode (`allow_row_break_across_pages = false`), last-page
  footnote reservation is now applied only to the true final page; non-final
  overflow/interim pages no longer reserve footnote height.
* Added report-writer regression coverage for both row-break and deterministic
  paths with grouped rows and `c_addrow()`.

# ksTFL 0.11.4

## Inline markup escaping

* Added support for escaped literal inline tag markers via `\\<` in the C++
  inline parser. Example: `\\<i>literal\\</i>` now renders as literal
  `<i>literal</i>` text rather than activating italic formatting.
* Updated `has_inline_markup()`, `parse_inline_markup()`, and
  `get_plain_text()` to treat escaped `<` as literal while preserving quick-path
  behavior.
* Added C++ and testthat coverage for escaped-tag handling and documented the
  syntax in README/pkgdown docs.

# ksTFL 0.11.3

## Bug fixes

* Fixed `inst/examples/full_cycle_render.R`: five `create_figure()` calls
  incorrectly passed non-existent `width`, `height`, and `device` arguments.
  Replaced with `tfl_set_options(figureWidth =, figureHeight =, figureDevice =)`
  calls placed immediately before each `create_figure()`.  `create_figure()`
  reads figure dimensions and device from session options at call time; only
  `dpi` is a valid direct argument.

# ksTFL 0.11.2

## `create_report()` accepts list-of-specs arguments

* `create_report()` now accepts plain `list` arguments whose elements are
  `TFL_spec` or `TFL_report` objects.  Specs may be built independently (e.g.
  in a loop or across separate program files), collected into a named list, and
  then passed in a single call:

  ```r
  specs <- list(t_dm = spec_dm, t_ae = spec_ae, l_subj = spec_listing)
  report <- create_report(specs)
  ```

  List slot names become the key prefix (`t_dm_<hash>`, `t_ae_<hash>`, …).
  Unnamed slots fall back to `<outer_arg_name>_<i>` (or `spec_<i>` when the
  outer arg is a literal `list(...)` call).  `TFL_report` elements inside a
  list are flattened with their original keys preserved.  Nested lists are
  rejected.

* `create_report()` now auto-disambiguates duplicate keys among newly-added
  specs by appending a numeric suffix (`_2`, `_3`, …) instead of erroring.
  A `cli_inform()` message is emitted for each renamed key.  Key collisions
  originating from two separate `TFL_report` arguments still trigger a hard
  error.

* List arguments may be freely mixed with variadic `TFL_spec` and `TFL_report`
  arguments in the same call.

* New showcase example:
  `inst/examples/showcase/18_list_of_specs_bundle.R`.

# ksTFL 0.11.1

## Vendor library upgrades

* **FreeType** upgraded 2.13.3 → 2.14.3 (latest upstream). Picks up
  ~18 months of glyph loader, CFF, and auto-hinter fixes. Customised
  `ftmodule.h` (restricting the compiled module set to what ksTFL
  actually uses) preserved on top of the new tree.
* **HarfBuzz** upgraded 10.2.0 → 14.2.0 (latest upstream). Incorporates
  four major releases of shaping/OpenType improvements and bug fixes.
  Our feature-disable flags (`HB_NO_SUBSET`, `HB_NO_COLOR`, `HB_NO_PAINT`,
  `HB_NO_STYLE`) carry over unchanged.

No behavioural change in ksTFL itself; all 19 test files continue to pass,
including measurement-sensitive paths (width recalc, column computation,
ggplot figure rendering, end-to-end DOCX write).

# ksTFL 0.11.0

## Code audit: bug fixes, correctness & performance

Three-batch sweep over the R and C++ codebases covering project-convention
compliance, thread safety, numeric correctness, locale independence, and hot
paths in the rendering engine.

### R — convention & correctness

* `stop()` / `warning()` replaced with `cli_abort()` / `cli_warn()` in
  `run_replay_app.R`, `run_styles_editor.R`, `ksTFL.R`.
* Figure scale modes now consistently reference `.const_figure_scale_modes`
  (in `spec_context.R`, `pkg_settings.R`).
* `sapply()` → `vapply()` (type-safe) across `spec_print.R`, `spec_context.R`,
  `pkg_settings.R`, `schema_serialize.R`.
* **`.env_eval()` no longer silently defaults to `spec$.metadata$data_env`**:
  the `env` argument is validated (non-null, `is.environment()`) and `cli_abort()`
  is raised otherwise. Eliminates a class of subtle dispatch bugs where an
  evaluation could bind against a stale `spec`.
* Removed dead schema fallbacks (`cs$label %||% cs$colLabel`, etc.) in
  `spec_print.R`; schema uses `label` / `format` only.

### C++ — correctness & safety

* **Font registry thread-safety** (`font_scanner.h/.cpp`): migrated to
  `std::shared_mutex`; reader accessors take `std::shared_lock` and return
  by value, so `tfl_rescan_fonts()` remains safe to call while renders run.
  (`std::call_once` rejected because rescanning is an explicit user feature.)
* **UTF-8 decoder validation** (`text_measurer.cpp`): each continuation byte
  is now checked for `10xxxxxx` bits; on malformed sequences the decoder
  emits U+FFFD and advances exactly one byte to resync.
* **Locale-independent numeric formatting** (`logical_table.cpp`):
  `apply_column_format()` switched from `std::strtod` to `std::from_chars<double>`;
  column format parsing is no longer affected by the process locale.
* **Column-width scaling precision** (`paginator.cpp`):
  `compute_segment_column_widths()` performs all arithmetic in `double` and
  clamps to `[0, INT64_MAX]` before narrowing to int64 EMU.
* **TOC style id generation** (`docx_emitter.cpp`): replaced `snprintf` into
  a fixed 64-byte buffer with `std::to_string` concatenation; buffer
  truncation is no longer possible.
* **Header-grid span/gap mismatch** (`logical_table.cpp`): previously a
  silent `break`; now emits an `Rcpp::warning` with row and span info
  (falls back to rendering without promotion).

### C++ — performance

* **Inline parser stack container** (`inline_parser.cpp`): replaced
  `std::stack<TagType>` with `std::vector<TagType>`; `ParserState::from_stack()`
  reduced from two full stack copies to a single reverse-iterator pass with
  inline Sup/Sub mutual exclusion. Closing-tag lookup uses `rbegin()`
  + `erase()` instead of a copy/push/pop loop.
* **Dedupe restoration at page boundaries** (`renderer.cpp`): reworked
  `restore_dedupe_at_page_boundaries()` from `O(pages · dedupe_cols · rows)`
  backward scans to a single forward pass with running per-column
  last-non-empty state, `O(rows + pages · dedupe_cols)`.
* **Redundant `FT_Set_Char_Size`** (`font_cache.cpp`): `CachedFace` now tracks
  `last_size_pt`; `get_hb_font()` skips FreeType resizing and
  `hb_ft_font_changed` when the face is already set to the requested size.
* **`try_emplace` in style-ref cache** (`paginator.cpp`): single hash lookup
  on both hit and miss paths.
* **`reserve()`** for output vectors in `parse_text_groups`,
  `parse_header_footer`, `parse_stub_columns`, `parse_columns`
  (`json_parser.cpp`) and for segment `column_indices` (`paginator.cpp`).
* **Cache `page_config.usable_width()`** once at the top of
  `Paginator::paginate()` instead of recomputing per segment.
* Removed redundant `dest.reserve()` calls in `xml_writer.cpp`
  `escape_text_into` / `escape_attr_into` (buffer pre-reserved 64KB).

### Polish

* `extract_number()` in `units.cpp`: renamed out-param and clarified
  contract (`end_pos` written at end, internal `pos` local).

# ksTFL 0.10.4

## Fixes

* **`continuousSection` semantics corrected in DOCX renderer**: section break type
  is now taken from the section/spec being emitted (not the next spec), so
  `continuousSection = TRUE` applies to the intended spec.
* **Body-level section properties honor `continuousSection`**: the last spec can
  now emit a body-level `w:type="continuous"`, allowing figure-to-table flow
  without an unintended final next-page break.
* **TOC-to-body transition behavior restored**: TOC remains separated with a
  `nextPage` break while in-body specs can still flow continuously as requested.
* Added/updated regression tests for multi-spec section break typing,
  including body-level `sectPr` behavior.

# ksTFL 0.10.3

## Internal C++ Engine

* **Optimised `get_plain_text()`** (`inline_parser.cpp`): replaced the
  parse-full-AST-then-extract approach with a single-pass tag-stripping
  scanner that reuses `extract_tag()`/`classify_tag()` directly, eliminating
  all intermediate `ParsedCell`/`TextRun` allocations.
* Added 16 unit tests for `get_plain_text()` covering all recognised tag
  types, `<br>` → space conversion, nested tags, and literal angle brackets.

# ksTFL 0.10.2

## Internal C++ Engine — Safety, Performance & Modernisation

* **Exception-safe font loading** (`font_cache.cpp`): `load_face()` now wraps
  `hb_ft_font_create_referenced()` in a try/catch block that calls
  `FT_Done_Face()` before rethrowing, preventing a FreeType handle leak on any
  HarfBuzz construction failure.
* **Eliminated redundant string lowering** (`font_cache.cpp`,
  `font_scanner.cpp`): `font_name_to_stem_hint()` already returns a lowercase
  string, so the second `to_lower` pass in `find_font_file()` was removed.
  `TargetFallback` structs now pre-compute a `target_lower` field so
  per-call lowering inside `get_fallback_family()` is avoided entirely.
* **In-place style cascade application** (`style_resolver.h`,
  `style_resolver.cpp`): new `apply_style_ref_inplace(StyleDef &, const
  std::string &)` mutates the target directly instead of copy-merge-return.
  All callers in `resolve_header_cell_style()`, `resolve_body_cell_style()`,
  `resolve_content_style()`, `resolve_body_text_style()` and
  `resolve_figure_caption_style()` converted to the in-place variant,
  eliminating one `StyleDef` copy per style-ref application.
* **Per-column base-style caches in paginator** (`paginator.cpp`): the row
  loop in `compute_row_heights_impl` now pre-computes `base_style_cache` and
  `addrow_style_cache` (indexed by column index) *before* iterating over rows,
  cutting repeated template-cascade merges (steps 1–5) to a one-time cost.
  A `style_ref_cache` (`std::unordered_map<std::string, const StyleDef*>`) is
  built once per segment to cache `find_style()` pointer lookups.
  A `requires std::invocable<…>` constraint was added to the template for
  earlier type-checking.
* **Pre-computed style caches in DOCX table emission** (`docx_emitter.h`,
  `docx_table.cpp`): `emit_table()` builds `base_style_cache` and
  `addrow_style_cache` once per segment and passes them to
  `emit_table_row()`, which now applies only row/cell overrides on top of the
  cached base instead of recomputing the full cascade for every cell.
* **Stack-allocated tag buffer** (`inline_parser.cpp`): `classify_tag()`
  replaced a heap-allocated `std::string lower` with a `char lower_buf[8]`
  stack buffer — tag names are at most 3 characters, so no heap allocation is
  needed per tag.
* **`std::format` for error messages** (`json_parser.cpp`, `renderer.cpp`,
  `font_cache.cpp`): all `throw RenderError("…" + var + "…")` patterns
  replaced with `std::format("…{}", var)`, removing temporary string
  concatenations (15 call sites total).

# ksTFL 0.10.1

## Fixes

* **Style deep-merge across `compute_cols()` blocks**: `.append_style_action()` no longer removes entire multi-column style actions when a later block partially overlaps columns; only the overlapping columns are surgically replaced, preserving styles on non-overlapping columns.
* **True recursive style merge**: `.merge_recursive()` now recurses into nested named sub-lists instead of performing a shallow `modifyList()` replace. Combining styles that share a top-level category (e.g. two styles both setting `font` properties) no longer silently drops properties from the first style.
* **Style application order preserved**: `._consolidate_styles_in_spec()` now merges styles in the order specified by the user (e.g. `f_combine("a", "b")` applies `a` first, then `b` wins) instead of sorting alphabetically.
* **`f_combine()` accepted in `c_style()`, `c_merge()`, `c_addrow()`**: `styleRef` parameters in row-action functions now accept multi-element style vectors produced by `f_combine()`.
* **`.combine_column_styles()` handles nested `f_combine()`**: replaced `do.call(f_combine, ...)` with direct `unlist()` + class assignment to correctly flatten style refs that already contain multi-element vectors.
* **`compute_cols()` accepts scalar `TRUE`/`FALSE`**: a scalar logical condition is now recycled to match `nrow(data)`, allowing `compute_cols(spec, TRUE, ...)` as shorthand for "all rows".
* **Missing `rlang::expr()` qualifier**: fixed unqualified `expr()` call in `.env_select()` that caused `could not find function "expr"` in clean R sessions.

# ksTFL 0.10.0

## New Features

* **Paragraph-level borders**: styles now support `<w:pBdr>` (paragraph borders) in addition to existing cell-level `<w:tcBorders>`. Paragraph borders underline only the text content within a cell, enabling visual gaps between spanning header groups without inserting dummy columns.
  - New `borders` parameter in `s_paragraph()` accepts a border spec built with `s_borders()` / `s_border()`.
  - C++ rendering engine emits `<w:pBdr>` elements in paragraph properties.
  - JSON schema (`styles_schema_v2.json`) updated to allow `borders` within paragraph definitions.
* New built-in atomic styles: `brw_thick` (4pt white right border), `blw_thick` (4pt white left border), `pb` (1pt paragraph bottom border), `pb_th` (0.5pt thin paragraph bottom border).

## Shiny Styles Editor

* Paragraph border controls (top, bottom, left, right) added to all text-style panels in the Shiny styles editor.

## Documentation

* Updated roxygen documentation for `s_paragraph()`, `s_borders()`, and `s_border()` to describe paragraph border usage.
* New "Paragraph-level borders" subsection and updated atom reference table in the Styling Guide vignette.
* New Example 3 (paragraph borders on spanning headers) in the Reporting Examples vignette.
* New Example 6 (spanning header gap technique) in the Real Examples vignette.

# ksTFL 0.9.0

## Build System

* HarfBuzz, FreeType, and minizip are now always compiled from vendored source during package installation, removing the runtime dependency on system `libharfbuzz`, `libfreetype`, and `libminizip` packages on Linux.
* The Linux build path now uses a committed vendored-source toolchain (`src/vendor/` plus `src/Makevars`) instead of `pkg-config` detection or optional system-library fallbacks.

## Documentation

* Updated installation instructions to remove the obsolete Linux runtime-package prerequisite step.
* Updated renderer architecture/build docs to describe vendored static compilation.

# ksTFL 0.8.0

## New Features

* Page settings (`p_page()` / `set_page_style()`) now support partial overrides — only explicitly specified fields override the template defaults, enabling lighter per-spec customisation.
* Per-column style mapping: character vector `style_refs` in `add_style()` now accepts a vector of length equal to the number of columns, with `NA` to skip individual columns.
* New `Listings_times` built-in template (Times New Roman variant of the Listings template).

## Fixes

* `add_header()` / `add_footer()` with `level` replacement now correctly returns the right `TFL_options_header` / `TFL_options_footer` class when used via `tfl_set_options()`.
* Default page settings changed from a fixed `A4 / portrait` override to `NULL`, so bare specs inherit all page properties from the active template without unintended overrides.

## Template Updates

* Refined font sizes, spacing, margins, and border widths across Carbon Dark, Classic (landscape/portrait), Default, and Listings templates.

## Documentation

* Added ksTFL cheat sheet (PDF and PowerPoint) to `inst/extdata`.

# ksTFL 0.7.9

## CI/CD

* Added CRAN-like repository structure for Linux binaries (Ubuntu and Fedora), enabling `install.packages()` from the release repo on Linux.
* Added Red Hat / Fedora binary build using a Fedora container in CI.
* GitHub Releases are now published to both the private and public (ksTFL-release) repositories.
* New manual workflow ("Upload Binary to Release Repo") for adding locally built packages (e.g., macOS) to the release repository.
* Added explicit pandoc setup to ensure vignettes build correctly on all platforms.
* Updated README installation instructions with per-platform sections.

# ksTFL 0.7.6

## Fixes

* Fixed inline markup paragraph handling so <p> produces real paragraph boundaries in emitted DOCX text groups (titles, subtitles, body text, footnotes), aligned with pagination measurement logic.
* Improved spacer-row border behavior: left/right borders are preserved through top/bottom empty spacer rows, while top/bottom lines remain suppressed as intended.

# ksTFL 0.7.5

## Documentation

* New vignette: "Real Examples with ksTFL" — five end-to-end clinical reporting examples (demographics table, UTF-8/multilingual table, AE spanning-header table, data listing with two-level TOC, and multi-figure combined report), each with embedded PDF output.
* Improved code comments and narrative descriptions across all example vignettes.
* Translated example scripts (`lb_lst_01_en.R`, `ae_tbl_exmpl.R`, `tmp_example.R`) from Russian to English.

# ksTFL 0.7.0

## New Features

* Added built-in style atoms for target font families: `font_arial`, `font_courier_new`, `font_times_new_roman`, `font_georgia`, `font_verdana`, and `font_trebuchet_ms`. These atoms set `font_name` only and are intended for composition with existing size, colour, alignment, and spacing atoms via `f_combine()`.

## Documentation

* Updated the styling and font-management articles to document target font family atoms and show how to combine them with other built-in style atoms.

