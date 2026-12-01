# test-34-renderer-correctness.R — regression tests for the 2026-12 fixes (II):
# Findings: F4 (merge over hidden column), F5 (figureStyle without tableStyle),
# F6 (#ByGroupN substitution), F7 (integer format overflow), F12 (empty
# recognized markup), U2 (cli_abort unreachable in condition env),
# F13 (ragged-data warning wording — non-breaking half of G2).

.png_for <- function(path, w = 400, h = 300) {
  grDevices::png(path, width = w, height = h)
  graphics::par(mar = c(1, 1, 1, 1)); graphics::plot(1:3, type = "p")
  invisible(grDevices::dev.off()); path
}

.render_dir <- function(tag) {
  d <- file.path(tempdir(), paste0(tag, as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d, "out"), recursive = TRUE)
  dir.create(file.path(d, "meta"), recursive = TRUE)
  d
}

.row_cells <- function(path, row_re = NULL) {
  xml <- docx_part_text(path)
  rows <- strsplit(xml, "<w:tr")[[-1]]
  rows
}

# ---- F4 -------------------------------------------------------------------

test_that("F4: merge spanning a hidden column emits one full-width leader cell", {
  df <- data.frame(A = c("a1", "a2"), B = c("b1", "b2"), C = c("c1", "c2"))
  spec <- create_table(df) |>
    define_cols(A, colWidth = "3cm") |>
    define_cols(B, colWidth = "3cm") |>
    define_cols(C, colWidth = "3cm") |>
    compute_cols(TRUE, c_merge(c("A", "B", "C"))) |>
    define_cols(B, isVisible = FALSE) |>
    add_title("merge+hidden")
  d <- .render_dir("f4")
  suppressWarnings(write_doc(create_report(spec), "mh", outDir = file.path(d, "out"),
                             metaPath = file.path(d, "meta"), verbose = FALSE))
  path <- file.path(d, "out", "mh.docx")
  expect_docx_valid(path)
  xml <- docx_part_text(path)

  grid <- regmatches(xml, regexpr("<w:tblGrid>.*?</w:tblGrid>", xml))
  ncols <- length(rx_all(grid, "<w:gridCol"))
  expect_equal(ncols, 2L)  # grid = visible cols A,C (B hidden contributes 0 width)

  # every data/body row containing 'a1'/'a2' must have a leader cell spanning
  # the FULL grid (gridSpan == ncols) — pre-fix it collapsed to span=1 and
  # dropped the C-column cell entirely.
  rows <- strsplit(xml, "<w:tr[ >]")[[1]][-1]
  merged <- grep("a1|a2", rows, value = TRUE)
  expect_gte(length(merged), 2L)
  for (r in merged) {
    gs <- rx_group(r, 'gridSpan w:val="([0-9]+)"', 1L)
    expect_equal(length(gs), 1L, info = "merged row has exactly one cell")
    expect_equal(as.integer(gs), ncols)
  }
})

# ---- F5 -------------------------------------------------------------------

test_that("F5: figureStyle is honored even when the template has no tableStyle", {
  p <- .png_for(file.path(tempdir(), "f5.png"))
  tpl_dir <- file.path(tempdir(), paste0("f5tpl", as.integer(runif(1, 1e8, 1e9))))
  dir.create(tpl_dir, recursive = TRUE)
  base <- jsonlite::fromJSON(system.file("templates", "Default.json", package = "ksTFL"),
                             simplifyVector = FALSE)
  base$figureStyle$caption$position <- "below"
  jsonlite::write_json(base, file.path(tpl_dir, "full_below.json"), auto_unbox = TRUE)
  min_only <- list(figureStyle = list(layout = list(alignment = "center"),
                                      caption = list(position = "below",
                                                     textStyleRef = "figureCaption")))
  jsonlite::write_json(min_only, file.path(tpl_dir, "min_below.json"), auto_unbox = TRUE)

  render_tpl <- function(tpl, nm) {
    d <- .render_dir("f5r")
    sp <- create_figure(p) |>
      add_subtitle("MYCAPTION") |>
      set_page_style(docTemplate = normalizePath(file.path(tpl_dir, tpl)))
    suppressWarnings(write_doc(create_report(sp), nm, outDir = file.path(d, "out"),
                               metaPath = file.path(d, "meta"), verbose = FALSE))
    docx_part_text(file.path(d, "out", paste0(nm, ".docx")))
  }
  full <- render_tpl("full_below.json", "full")
  min  <- render_tpl("min_below.json", "min")

  # control: with tableStyle present, caption AFTER drawing already worked
  expect_true(regexpr("MYCAPTION", full) > regexpr("<w:drawing", full))
  # the fix: figureStyle-only template must behave identically
  expect_true(regexpr("MYCAPTION", min) > regexpr("<w:drawing", min))
})

# ---- F6 -------------------------------------------------------------------

test_that("F6: 10-level #ByGroup10 no longer corrupted by #ByGroup1 prefix", {
  df <- as.data.frame(setNames(rep(list("VALJ"), 10), paste0("G", 1:10)))
  df$V <- 1
  spec <- create_table(df) |>
    define_cols(G1, isGrouping = TRUE) |> define_cols(G2, isGrouping = TRUE) |>
    define_cols(G3, isGrouping = TRUE) |> define_cols(G4, isGrouping = TRUE) |>
    define_cols(G5, isGrouping = TRUE) |> define_cols(G6, isGrouping = TRUE) |>
    define_cols(G7, isGrouping = TRUE) |> define_cols(G8, isGrouping = TRUE) |>
    define_cols(G9, isGrouping = TRUE) |> define_cols(G10, isGrouping = TRUE) |>
    add_title("T") |> add_subtitle("ten = #ByGroup10 | one = #ByGroup1")
  d <- .render_dir("f6")
  suppressWarnings(write_doc(create_report(spec), "bg", outDir = file.path(d, "out"),
                             metaPath = file.path(d, "meta"), verbose = FALSE))
  xml <- docx_part_text(file.path(d, "out", "bg.docx"))
  sub <- grep("ten =", gsub("<[^>]*>", "", xml), value = TRUE)
  expect_match(paste(sub, collapse = "|"), "ten = VALJ \\| one = VALJ")
  expect_no_match(paste(sub, collapse = "|"), "VALJ0")
})

# ---- F7 -------------------------------------------------------------------

test_that("F7: %d on large doubles prints sane values, not int32 garbage", {
  df <- data.frame(L = c("big", "ok", "huge"),
                   X = c(3e9, 42, 1e15), stringsAsFactors = FALSE)
  spec <- create_table(df) |> define_cols(X, format = "%d") |> add_title("F7")
  d <- .render_dir("f7")
  suppressWarnings(write_doc(create_report(spec), "intfmt", outDir = file.path(d, "out"),
                             metaPath = file.path(d, "meta"), verbose = FALSE))
  texts <- gsub("<[^>]*>", "", rx_all(docx_part_text(file.path(d, "out", "intfmt.docx")),
                                      "<w:t[^>]*>[^<]+</w:t>"))
  expect_true("3000000000" %in% texts,  info = paste(texts, collapse = " | "))
  expect_true("42" %in% texts)
  expect_true("1000000000000000" %in% texts)
  expect_false(any(grepl("-2147483648", texts, fixed = TRUE)))
})

# ---- F12 ------------------------------------------------------------------

test_that("F12: empty recognized markup renders as empty, unknown tags stay literal", {
  df <- data.frame(A = c("<b></b>", "keep"), B = c("<i></i>", "y"),
                   C = c("<zz></zz>", "z"), stringsAsFactors = FALSE)
  spec <- create_table(df) |> add_title("F12")
  d <- .render_dir("f12")
  suppressWarnings(write_doc(create_report(spec), "em", outDir = file.path(d, "out"),
                             metaPath = file.path(d, "meta"), verbose = FALSE))
  xml <- docx_part_text(file.path(d, "out", "em.docx"))
  expect_no_match(xml, "&lt;b&gt;&lt;/b&gt;")   # was literal before the fix
  expect_no_match(xml, "&lt;i&gt;&lt;/i&gt;")
  expect_match(xml, "&lt;zz&gt;&lt;/zz&gt;")    # unknown tag literalization is by design
})

# ---- U2 -------------------------------------------------------------------

test_that("U2: firstOfBlock multi-column guard reports the intended message", {
  df <- data.frame(SOC = c("G","G","N","N"), PT = c("a","b","c","d"))
  # multi-column must be passed as ONE vector expression (positional 2nd arg
  # is n=); the guard's cli_abort previously died with
  # 'could not find function "cli_abort"' inside the condition env.
  expect_error(
    suppressWarnings(write_doc(create_report(
      create_table(df) |> compute_cols(firstOfBlock(c(SOC, PT)), c_clear(PT))
    ), "u2", outDir = .render_dir("u2"), metaPath = .render_dir("u2m"), verbose = FALSE)),
    "Multiple columns specified")
})

# ---- F13 (hard error since 0.12.5) -----------------------------------------

test_that("F13: ragged data JSON is a hard error (longer column)", {
  df <- data.frame(A = c("a1","a2","a3"), B = c("b1","b2","b3"))
  d <- .render_dir("f13")
  s <- suppressWarnings(save_report(create_report(create_table(df) |> add_title("F13")),
                                    "f13", outDir = file.path(d, "out"), metaPath = file.path(d, "meta")))
  spec_json <- file.path(d, "meta", s$spec_file)
  sp <- jsonlite::fromJSON(spec_json, simplifyVector = FALSE)
  refs <- unlist(lapply(setdiff(names(sp), "_metadata"), function(k)
    if (identical(sp[[k]]$document$docType, "Table")) as.character(sp[[k]]$dataRef)))
  jf <- file.path(d, "meta", paste0(refs[1], ".json"))
  j <- jsonlite::fromJSON(jf, simplifyVector = FALSE)
  j$B <- c(j$B, "extra4", "extra5")
  jsonlite::write_json(j, jf, auto_unbox = TRUE)
  expect_error(ksTFL:::render_docx(spec_json, output_path = file.path(d, "out", "rag.docx")),
               "Corrupted data JSON")
  expect_false(file.exists(file.path(d, "out", "rag.docx")))   # F11: nothing published
})

test_that("F13: shorter column also hard-errors (no silent padding)", {
  df <- data.frame(A = c("a1","a2","a3"), B = c("b1","b2","b3"))
  d <- .render_dir("f13s")
  s <- suppressWarnings(save_report(create_report(create_table(df) |> add_title("F13s")),
                                    "f13s", outDir = file.path(d, "out"), metaPath = file.path(d, "meta")))
  spec_json <- file.path(d, "meta", s$spec_file)
  sp <- jsonlite::fromJSON(spec_json, simplifyVector = FALSE)
  refs <- unlist(lapply(setdiff(names(sp), "_metadata"), function(k)
    if (identical(sp[[k]]$document$docType, "Table")) as.character(sp[[k]]$dataRef)))
  jf <- file.path(d, "meta", paste0(refs[1], ".json"))
  j <- jsonlite::fromJSON(jf, simplifyVector = FALSE)
  j$B <- j$B[1:2]
  jsonlite::write_json(j, jf, auto_unbox = TRUE)
  expect_error(ksTFL:::render_docx(spec_json, output_path = file.path(d, "out", "rag2.docx")),
               "Corrupted data JSON")
})

# ---- F2 (hard error since 0.12.5) ------------------------------------------

test_that("F2: missing table data JSON aborts the render with a clear message", {
  df <- data.frame(A = c("x","y","z"), V = 1:3)
  d <- .render_dir("f2h")
  s <- suppressWarnings(save_report(create_report(create_table(df) |> add_title("T1")),
                                    "f2h", outDir = file.path(d, "out"), metaPath = file.path(d, "meta")))
  spec_json <- file.path(d, "meta", s$spec_file)
  sp <- jsonlite::fromJSON(spec_json, simplifyVector = FALSE)
  refs <- unlist(lapply(setdiff(names(sp), "_metadata"), function(k)
    if (identical(sp[[k]]$document$docType, "Table")) as.character(sp[[k]]$dataRef)))
  file.remove(file.path(d, "meta", paste0(refs[1], ".json")))
  expect_error(suppressWarnings(ksTFL:::render_docx(spec_json, output_path = file.path(d, "out", "gone.docx"))),
               "Table data file not found")
  expect_false(file.exists(file.path(d, "out", "gone.docx")))
})
