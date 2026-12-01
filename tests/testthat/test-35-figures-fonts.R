# test-35-figures-fonts.R — regression tests for the 2026-12 fixes (III):
# F9: fitKeepAR must read JPEG intrinsic AR even when the SOF marker hides
# behind large APPn (EXIF/thumbnail) segments > 64 KiB.
# (F14 is determinism-only: recursive_directory_iterator results are now
#  collected and std::sorted before scanning — no observable functional
#  surface to pin on a single filesystem; code-reviewed + live-verified.)

# Build a JPEG with two 40 KiB APP1 filler segments right after SOI,
# pushing any SOF marker beyond the old 64 KiB read window. Pure base R.
.pad_jpeg_headers <- function(src, dst, seg_bytes = 40 * 1024L, n = 2L) {
  b <- readBin(src, "raw", n = file.size(src))
  stopifnot(b[1] == as.raw(0xFF), b[2] == as.raw(0xD8))
  payload <- c(as.raw(c(0x45, 0x58, 0x49, 0x46)), raw(seg_bytes - 4L))  # "EXIF" + zero filler
  seglen <- length(payload) + 2L
  seg <- c(as.raw(0xFF), as.raw(0xE1),
           as.raw(bitwAnd(bitwShiftR(seglen, 8), 0xFF)), as.raw(bitwAnd(seglen, 0xFF)),
           payload)
  out <- c(b[1:2], rep(seg, n), b[-(1:2)])
  writeBin(out, dst)
  dst
}

# extent cx/cy (EMU) of the first drawing in a DOCX (local copy of the
# test-32 helper; testthat sources files independently)
figure_extent <- function(docx) {
  x <- docx_part_text(docx)
  m <- regmatches(x, regexpr('<wp:extent cx="[0-9]+" cy="[0-9]+"', x))
  if (!length(m)) return(NULL)
  nums <- as.numeric(regmatches(m, gregexpr("[0-9]+", m))[[1]])
  c(cx = nums[1], cy = nums[2])
}

test_that("F9: fitKeepAR keeps source AR when EXIF APP1 headers exceed 64 KiB", {
  src <- file.path(tempdir(), "f9_small.jpg")
  grDevices::jpeg(src, width = 400, height = 200)
  graphics::par(mar = c(1, 1, 1, 1)); graphics::plot(1:3, type = "p")
  invisible(grDevices::dev.off())

  # control: unmodified JPEG already resolves (aspect 2.0)
  d1 <- file.path(tempdir(), paste0("f9c", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d1, "out"), recursive = TRUE)
  dir.create(file.path(d1, "meta"), recursive = TRUE)
  suppressWarnings(write_doc(
    create_report(create_figure(src) |> set_document(figureScaleMode = "fitKeepAR")),
    "clean", outDir = file.path(d1, "out"), metaPath = file.path(d1, "meta"), verbose = FALSE))
  e0 <- figure_extent(file.path(d1, "out", "clean.docx"))
  expect_false(is.null(e0))
  expect_equal(e0[["cx"]] / e0[["cy"]], 2, tolerance = 0.02)

  # the fix: padded JPEG (headers > 64 KiB) must resolve to the SAME AR
  big <- .pad_jpeg_headers(src, file.path(tempdir(), "f9_big.jpg"))
  d2 <- file.path(tempdir(), paste0("f9b", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d2, "out"), recursive = TRUE)
  dir.create(file.path(d2, "meta"), recursive = TRUE)
  suppressWarnings(write_doc(
    create_report(create_figure(big) |> set_document(figureScaleMode = "fitKeepAR")),
    "padded", outDir = file.path(d2, "out"), metaPath = file.path(d2, "meta"), verbose = FALSE))
  e1 <- figure_extent(file.path(d2, "out", "padded.docx"))
  expect_false(is.null(e1))
  # pre-fix: AR fell back to the fitWidth box (~1.5) — distorted embed
  expect_equal(e1[["cx"]] / e1[["cy"]], 2, tolerance = 0.02)
})
