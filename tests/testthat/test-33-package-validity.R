# test-33-package-validity.R — regression tests for the 2026-12 fixes (I):
# Findings: F1 (figure rId/media desync on missing file), F3 (.jpg/.JPG content
# types + case-variant resolution), F10 (XML-illegal control chars).
# Uses helper-docx.R tiers (expect_docx_valid / docx_parts / docx_part_text).

.local_png <- function(path, w = 400, h = 300) {
  grDevices::png(path, width = w, height = h)
  graphics::par(mar = c(1, 1, 1, 1))
  graphics::plot(1:3, type = "p")
  invisible(grDevices::dev.off())
  path
}

.local_jpeg <- function(path, w = 400, h = 300) {
  grDevices::jpeg(path, width = w, height = h)
  graphics::par(mar = c(1, 1, 1, 1))
  graphics::plot(1:3, type = "p")
  invisible(grDevices::dev.off())
  path
}

.media_names <- function(path) {
  basename(grep("^word/media/", docx_parts(path), value = TRUE))
}

.rel_image_pairs <- function(path) {
  xml <- docx_part_text(path, "word/_rels/document.xml.rels")
  ids <- rx_group(xml, '<Relationship Id="(rId[0-9]+)" Type="[^"]*image"', 1L)
  tg  <- rx_group(xml, '<Relationship Id="rId[0-9]+" Type="[^"]*image" Target="([^"]+)"', 1L)
  data.frame(rid = ids, target = tg, stringsAsFactors = FALSE)
}

.embed_ids <- function(path) {
  xml <- docx_part_text(path)
  unique(gsub('r:embed="|"', "", rx_all(xml, 'r:embed="rId[0-9]+"')))
}

# ---- F1 -------------------------------------------------------------------

test_that("F1: missing figure file leaves NO dangling rel; surviving figures align", {
  a <- .local_png(file.path(tempdir(), "f1_a.png"))
  b <- .local_png(file.path(tempdir(), "f1_b.png"))
  cc <- .local_png(file.path(tempdir(), "f1_c.png"))
  rep <- create_report(
    create_figure(a) |> add_title("A"),
    create_figure(b) |> add_title("B"),
    create_figure(cc) |> add_title("C"))
  d <- file.path(tempdir(), paste0("f1d", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d, "out"), recursive = TRUE)
  dir.create(file.path(d, "meta"), recursive = TRUE)
  s <- suppressWarnings(save_report(rep, "f1", outDir = file.path(d, "out"),
                                   metaPath = file.path(d, "meta")))
  spec_json <- file.path(d, "meta", s$spec_file)
  sp <- jsonlite::fromJSON(spec_json, simplifyVector = FALSE)
  refs <- vapply(setdiff(names(sp), "_metadata"), function(k) {
    if (identical(sp[[k]]$document$docType, "Figure")) as.character(sp[[k]]$dataRef) else NA_character_
  }, character(1))
  refs <- stats::na.omit(refs)
  file.remove(file.path(d, "meta", paste0(refs[2], ".png")))  # delete MIDDLE figure payload

  suppressWarnings(ksTFL:::render_docx(spec_json, output_path = file.path(d, "out", "f1.docx")))
  path <- file.path(d, "out", "f1.docx")
  expect_docx_valid(path)

  media <- .media_names(path)
  expect_equal(length(media), 2L)
  expect_setequal(media, c("image4.png", "image5.png"))   # contiguous, no hole

  rl <- .rel_image_pairs(path)
  expect_equal(nrow(rl), 2L)                              # NO ghost relationship
  expect_equal(rl$rid, c("rId4", "rId5"))                 # numbering == media counter
  expect_setequal(sub("media/", "", rl$target), media)    # every target exists in ZIP

  # every embed reference in document.xml resolves to a declared image rel
  expect_setequal(.embed_ids(path), c("rId4", "rId5"))
})

# ---- F3 -------------------------------------------------------------------

test_that("F3: .jpg figure — [Content_Types] declares the extension actually written", {
  jpg <- .local_jpeg(file.path(tempdir(), "f3.jpg"))
  d <- file.path(tempdir(), paste0("f3d", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d, "out"), recursive = TRUE)
  dir.create(file.path(d, "meta"), recursive = TRUE)
  suppressWarnings(write_doc(create_report(create_figure(jpg) |> add_title("jpg")),
                             "f3doc", outDir = file.path(d, "out"),
                             metaPath = file.path(d, "meta"), verbose = FALSE))
  path <- file.path(d, "out", "f3doc.docx")
  expect_docx_valid(path)
  expect_identical(.media_names(path), "image4.jpg")
  ct <- docx_part_text(path, "[Content_Types].xml")
  expect_match(ct, 'Extension="jpg"', fixed = TRUE)
  expect_no_match(ct, 'Extension="jpeg"')   # nothing with .jpeg was written
  rl <- .rel_image_pairs(path)
  expect_equal(rl$target, "media/image4.jpg")
})

test_that("F3: .JPG (uppercase source extension) resolves and ships lowercase media", {
  src <- .local_jpeg(file.path(tempdir(), "f3u.jpg"))
  up <- file.path(tempdir(), "f3u.JPG")
  file.copy(src, up, overwrite = TRUE)
  d <- file.path(tempdir(), paste0("f3ud", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d, "out"), recursive = TRUE)
  dir.create(file.path(d, "meta"), recursive = TRUE)
  suppressWarnings(write_doc(create_report(create_figure(up) |> add_title("JPG")),
                             "f3udoc", outDir = file.path(d, "out"),
                             metaPath = file.path(d, "meta"), verbose = FALSE))
  path <- file.path(d, "out", "f3udoc.docx")
  expect_docx_valid(path)
  expect_identical(.media_names(path), "image4.jpg")     # pre-fix: media EMPTY
  ct <- docx_part_text(path, "[Content_Types].xml")
  expect_match(ct, 'Extension="jpg"', fixed = TRUE)
  expect_match(docx_part_text(path), 'r:embed="rId4"', fixed = TRUE)
})

test_that("F3: mixed png+jpg declares both defaults; rels align with media one-to-one", {
  png_f <- .local_png(file.path(tempdir(), "f3m.png"))
  jpg_f <- .local_jpeg(file.path(tempdir(), "f3m.jpg"))
  d <- file.path(tempdir(), paste0("f3md", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d, "out"), recursive = TRUE)
  dir.create(file.path(d, "meta"), recursive = TRUE)
  suppressWarnings(write_doc(create_report(create_figure(png_f) |> add_title("P"),
                                           create_figure(jpg_f) |> add_title("J")),
                             "f3mdoc", outDir = file.path(d, "out"),
                             metaPath = file.path(d, "meta"), verbose = FALSE))
  path <- file.path(d, "out", "f3mdoc.docx")
  expect_docx_valid(path)
  media <- .media_names(path)
  expect_setequal(media, c("image4.png", "image5.jpg"))
  ct <- docx_part_text(path, "[Content_Types].xml")
  expect_match(ct, 'Extension="png"', fixed = TRUE)
  expect_match(ct, 'Extension="jpg"', fixed = TRUE)
  rl <- .rel_image_pairs(path)
  expect_setequal(sub("media/", "", rl$target), media)
})

# ---- F10 ------------------------------------------------------------------

test_that("F10: control chars become U+FFFD; every XML part stays well-formed", {
  df <- data.frame(A = c("ok", "x"), stringsAsFactors = FALSE)
  df$A[2] <- "a\x01b"
  d <- file.path(tempdir(), paste0("f10d", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d, "out"), recursive = TRUE)
  dir.create(file.path(d, "meta"), recursive = TRUE)
  suppressWarnings(write_doc(create_report(create_table(df) |> add_title("F10")),
                             "ctrl", outDir = file.path(d, "out"),
                             metaPath = file.path(d, "meta"), verbose = FALSE))
  path <- file.path(d, "out", "ctrl.docx")
  raw <- docx_part_text(path)
  expect_false(grepl("\x01", raw, fixed = TRUE))
  expect_match(raw, "a\xEF\xBF\xBDb", fixed = TRUE)
  expect_docx_valid(path)   # xml2 well-formedness across all parts
})
