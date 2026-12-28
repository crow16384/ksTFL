# Run from the package root after writing the top NEWS.md section under
# "# ksTFL (development version)" or the new release heading.
# Rscript tools/update-version.R X.Y.Z   rebuild and verify the release site
# Rscript tools/update-version.R --check   verify the current version
args <- commandArgs(trailingOnly = TRUE)
version_pattern <- "[0-9]+\\.[0-9]+\\.[0-9]+"
if (length(args) != 1L ||
    !grepl(paste0("^(--check|", version_pattern, ")$"), args[[1L]])) {
  stop("Usage: Rscript tools/update-version.R X.Y.Z | --check", call. = FALSE)
}

check_only <- identical(args[[1L]], "--check")
description <- read.dcf("DESCRIPTION", fields = c("Package", "Version"))
if (!identical(unname(description[1L, "Package"]), "ksTFL")) {
  stop("Run this script from the ksTFL package root.", call. = FALSE)
}
previous_version <- unname(description[1L, "Version"])
version <- if (check_only) previous_version else args[[1L]]
if (package_version(version) < package_version(previous_version)) {
  stop("The new version must be at least ", previous_version, ".", call. = FALSE)
}

replace_line <- function(lines, pattern, replacement, path) {
  matched <- grep(pattern, lines)
  if (length(matched) != 1L) {
    stop("Expected one version line in ", path, call. = FALSE)
  }
  lines[matched] <- replacement
  lines
}

metadata_path <- "codemeta.json"
font_guide_path <- "vignettes/Font_Management.Rmd"
news_heading <- paste("ksTFL", version)
citation <- paste("R package version", version)
font_banner <- sprintf("ksTFL v%s - Clinical TFL Framework", version)

files <- list(
  DESCRIPTION = readLines("DESCRIPTION"),
  "codemeta.json" = readLines(metadata_path),
  "vignettes/Font_Management.Rmd" = readLines(font_guide_path),
  "NEWS.md" = readLines("NEWS.md")
)
updated <- files
updated$DESCRIPTION <- replace_line(files$DESCRIPTION, "^Version: ",
                                    paste("Version:", version), "DESCRIPTION")
updated[[metadata_path]] <- replace_line(files[[metadata_path]], '^  "version": ',
                                        sprintf('  "version": "%s",', version), metadata_path)
updated[[metadata_path]] <- replace_line(updated[[metadata_path]],
                                        '^      "description": "R package version ',
                                        sprintf('      "description": "%s"', citation),
                                        metadata_path)
updated[[font_guide_path]] <- replace_line(files[[font_guide_path]],
                                          "^ksTFL v[0-9.]+ - Clinical TFL Framework$",
                                          font_banner, font_guide_path)

first_heading <- which(grepl("^# ", files$NEWS.md))[1L]
if (!check_only && identical(files$NEWS.md[first_heading], "# ksTFL (development version)")) {
  updated$NEWS.md[first_heading] <- paste("#", news_heading)
}
if (!identical(updated$NEWS.md[first_heading], paste("#", news_heading))) {
  stop("Prepare the top NEWS.md section for ", news_heading, ".", call. = FALSE)
}

changed <- names(files)[!mapply(identical, files, updated)]
if (check_only && length(changed)) {
  stop("Stale version in: ", paste(changed, collapse = ", "), call. = FALSE)
}
if (!check_only) {
  for (path in changed) {
    writeLines(updated[[path]], path)
  }
  pkgdown::build_site(preview = FALSE, new_process = FALSE)
}

articles <- tools::file_path_sans_ext(list.files("vignettes", pattern = "\\.Rmd$"))
required <- c("index.html", "authors.html", "news/index.html",
              file.path("articles", paste0(articles, ".html")), "search.json")
missing <- required[!file.exists(file.path("docs", required))]
if (length(missing)) {
  stop("Missing pkgdown files: ", paste(missing, collapse = ", "), call. = FALSE)
}

pages <- list.files("docs", "\\.html$", recursive = TRUE, full.names = TRUE)
stale <- vapply(pages, function(path) {
  page <- xml2::read_html(path)
  navbar <- xml2::xml_find_first(page, "//a[contains(@class, 'navbar-brand')]")
  if (inherits(navbar, "xml_missing")) {
    return(sub("^docs/", "", path) %in% required)
  }
  badges <- xml2::xml_find_all(page, "//small[contains(@class, 'nav-text')]")
  !identical(xml2::xml_text(badges, trim = TRUE), version)
}, logical(1))
if (any(stale)) {
  stop("Missing or stale pkgdown version badge in: ", paste(pages[stale], collapse = ", "),
       call. = FALSE)
}

check_site_text <- function(text, expected, path) {
  if (!any(grepl(expected, text, fixed = TRUE))) {
    stop("Missing current version in ", path, call. = FALSE)
  }
}

authors_path <- "docs/authors.html"
authors <- readLines(authors_path, warn = FALSE)
citations <- regmatches(authors, gregexpr(paste("R package version", version_pattern), authors))
if (!identical(unlist(citations, use.names = FALSE), rep(citation, 2L))) {
  stop("Missing or stale citation version in ", authors_path, call. = FALSE)
}
news_path <- "docs/news/index.html"
news <- xml2::read_html(news_path)
latest_release <- xml2::xml_find_first(news, "//h2[@class='pkg-version']")
if (!identical(xml2::xml_attr(latest_release, "data-toc-text"), version)) {
  stop("Missing or stale release heading in ", news_path, call. = FALSE)
}
font_article <- "docs/articles/Font_Management.html"
check_site_text(readLines(font_article, warn = FALSE), font_banner, font_article)

search_path <- "docs/search.json"
search <- jsonlite::fromJSON(search_path, simplifyVector = FALSE)
check_search_text <- function(suffix, field, expected) {
  entries <- Filter(function(entry) {
    is.character(entry$path) && any(endsWith(entry$path, suffix))
  }, search)
  text <- unlist(lapply(entries, `[[`, field), use.names = FALSE)
  check_site_text(text, expected, paste(search_path, suffix))
}
check_search_text("/authors.html", "text", citation)
check_search_text("/authors.html", "code", citation)
check_search_text("/news/index.html", "title", news_heading)
check_search_text("/articles/Font_Management.html", "code", font_banner)

message("Verified ksTFL ", version, " in package sources, site badges, and search index.")
