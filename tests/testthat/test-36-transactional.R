# test-36-transactional.R — regression tests for the 2026-12 fixes (IV):
# F11: no partial .docx at target on mid-emit failure (atomic tmp+rename,
#      add_file validates size/full-read).
# F15: save_report stages its whole payload; a mid-loop abort leaves metaPath
#      untouched (no orphan data files); vanished figure sources warn loudly.
# F16: .merge_recursive no longer drops unnamed-list content.
# F17: single .schema_cache definition (cleanup guard).
# F18: .clear_context pops its own context entry, not blindly the stack tail.

# ---- F11 ------------------------------------------------------------------

test_that("F11: packager failure leaves NO partial DOCX and no .tmp residue", {
  png_f <- file.path(tempdir(), "f11.png")
  grDevices::png(png_f, width = 400, height = 300)
  graphics::par(mar = c(1, 1, 1, 1)); graphics::plot(1:3, type = "p")
  invisible(grDevices::dev.off())
  d <- file.path(tempdir(), paste0("f11d", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d, "out"), recursive = TRUE)
  dir.create(file.path(d, "meta"), recursive = TRUE)
  s <- suppressWarnings(save_report(create_report(create_figure(png_f) |> add_title("F11")),
                                    "f11", outDir = file.path(d, "out"), metaPath = file.path(d, "meta")))
  # swap the figure payload for a DIRECTORY: fs::exists() accepts it during
  # resolution, then add_file() must fail on size/read validation
  ref <- list.files(file.path(d, "meta"), pattern = "^0001_.*[.]png$")[1]
  payload <- file.path(d, "meta", ref)
  file.remove(payload)
  dir.create(payload)

  target <- file.path(d, "out", "broken.docx")
  expect_error(suppressWarnings(ksTFL:::render_docx(file.path(d, "meta", s$spec_file),
                                                    output_path = target)),
               "ZIP|read|size")
  expect_false(file.exists(target))          # pre-fix: corrupt file at target
  expect_false(file.exists(paste0(target, ".tmp")))
})

# ---- F15 ------------------------------------------------------------------

test_that("F15: mid-loop save abort leaves metaPath completely untouched", {
  df <- data.frame(A = c("x", "y"), V = 1:2)
  png_f <- file.path(tempdir(), "f15g.png")
  grDevices::png(png_f, width = 400, height = 300)
  graphics::par(mar = c(1, 1, 1, 1)); graphics::plot(1:3, type = "p")
  invisible(grDevices::dev.off())
  tbl <- create_table(df) |> add_title("T1")        # staged FIRST (would orphan)
  fig <- create_figure(png_f) |> add_title("G") |> set_document(hasData = TRUE)
  unlink(png_f)                                     # source vanishes before save
  d <- file.path(tempdir(), paste0("f15d", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d, "meta"), recursive = TRUE)
  expect_error(suppressWarnings(save_report(create_report(tbl, fig), "f15",
                                            outDir = file.path(d, "out"),
                                            metaPath = file.path(d, "meta"))))
  # pre-fix: table data JSON + partial index remained as orphans in metaPath
  expect_setequal(list.files(file.path(d, "meta")), character(0))
})

test_that("F15: vanished figure source (hasData=FALSE) now warns instead of silent skip", {
  png_f <- file.path(tempdir(), "f15w.png")
  grDevices::png(png_f, width = 400, height = 300)
  graphics::par(mar = c(1, 1, 1, 1)); graphics::plot(1:3, type = "p")
  invisible(grDevices::dev.off())
  fig <- create_figure(png_f) |> add_title("G")
  unlink(png_f)
  d <- file.path(tempdir(), paste0("f15wd", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d, "meta"), recursive = TRUE)
  expect_warning(suppressMessages(save_report(create_report(fig), "f15w",
                                              outDir = file.path(d, "out"),
                                              metaPath = file.path(d, "meta"))),
                 "not found at save time")
})

test_that("F15: successful save publishes exactly the same file set as before", {
  df <- data.frame(A = c("x", "y"), V = 1:2)
  d <- file.path(tempdir(), paste0("f15ok", as.integer(runif(1, 1e8, 1e9))))
  dir.create(file.path(d, "meta"), recursive = TRUE)
  s <- suppressWarnings(save_report(create_report(create_table(df) |> add_title("T")),
                                    "f15ok", outDir = file.path(d, "out"),
                                    metaPath = file.path(d, "meta")))
  files <- list.files(file.path(d, "meta"))
  expect_true(s$spec_file %in% files)
  expect_true("_index.json" %in% files)
  expect_true(any(grepl("^0001_.*[.]json$", files)))
})

# ---- F16 ------------------------------------------------------------------

test_that("F16: unnamed lists merge positionally instead of being dropped", {
  r1 <- ksTFL:::.merge_recursive(list("a", "b"), list("c"))
  expect_equal(r1, list("c", "b"))            # y wins shared positions, y tail kept
  r2 <- ksTFL:::.merge_recursive(list(x = 1), list(y = 2))
  expect_equal(r2, list(x = 1, y = 2))        # named semantics unchanged
  r3 <- ksTFL:::.merge_recursive(list(a = 1, "m"), list(b = 2))
  expect_equal(length(r3), 2L)
  expect_equal(r3[[1]], 2)                    # named key 'a'/'b' both present per position? no: pos merge
})

# ---- F17 ------------------------------------------------------------------

test_that("F17: single .schema_cache definition, cache lifecycle intact", {
  expect_true(is.environment(ksTFL:::.schema_cache))
  # populate + clear must keep working with the constants.R copy deleted
  tf <- tempfile(fileext = ".json")
  writeLines('{"type":"object","properties":{}}', tf)
  sch <- jsonlite::fromJSON(tf, simplifyVector = FALSE)
  resolved <- ksTFL:::.resolve_refs(sch)
  ksTFL:::.clear_schema_cache()
  expect_true(is.environment(ksTFL:::.schema_cache))
  expect_length(ls(ksTFL:::.schema_cache), 0L)
})

# ---- F18 ------------------------------------------------------------------

test_that("F18: out-of-order clear pops its own entry, not the stack tail", {
  env1 <- new.env(parent = emptyenv())
  env2 <- new.env(parent = emptyenv())
  st0 <- get("stack", envir = ksTFL:::.context_marker_env)
  ksTFL:::.set_context(env1, "ctxA")
  ksTFL:::.set_context(env2, "ctxB")          # stack: ..., ctxA, ctxB
  ksTFL:::.clear_context(env1)                # must remove ctxA, keep ctxB (top)
  st1 <- get("stack", envir = ksTFL:::.context_marker_env)
  expect_false("ctxA" %in% st1)
  expect_true("ctxB" %in% st1)
  ksTFL:::.clear_context(env2)
  st2 <- get("stack", envir = ksTFL:::.context_marker_env)
  expect_false("ctxB" %in% st2)
  # legacy unpaired clear (no marker in env): pops tail, never errors on empty
  env3 <- new.env(parent = emptyenv())
  expect_silent(ksTFL:::.clear_context(env3))
  expect_identical(get("stack", envir = ksTFL:::.context_marker_env), st2)
})
