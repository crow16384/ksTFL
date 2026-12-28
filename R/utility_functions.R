##==================================================================
## Utility functions used internally in the ksTFL package
##==================================================================


utils::globalVariables(
  c(
    "__data__",
    "__mask__",
    "spec",
    ".get_names", "rowNumber"
  )
)

#' Check if Value is Scalar and Atomic
#'
#' Validates that input is a single atomic value (not a list or vector of length > 1).
#' Used for type coercion validation to prevent composite structures.
#'
#' @param x The object to check
#'
#' @return Logical TRUE if scalar atomic, FALSE otherwise
#'
#' @keywords internal
#' @noRd
.is_scalar_atomic <- function(x) {
  is.atomic(x) && length(x) <= 1L
}

#' Check if Input is a Readable File Path
#'
#' Validates that input is a character string pointing to an existing,
#' readable file (not a directory).
#'
#' @param x The object to check
#'
#' @return Logical TRUE if valid file path, FALSE otherwise
#'
#' @keywords internal
#' @noRd
.is_readable_dir <- function(x) {
  is.character(x) &&
    length(x) == 1L &&
    dir.exists(x) &&
    file.access(x, 4) == 0
}


#' Check if Input is a Readable File Path
#'
#' Validates that input is a character string pointing to an existing,
#' readable file (not a directory).
#'
#' @param x The object to check
#'
#' @return Logical TRUE if valid file path, FALSE otherwise
#'
#' @keywords internal
#' @noRd
.is_readable_file <- function(x) {
  is.character(x) &&
    length(x) == 1L &&
    file.exists(x) &&
    !dir.exists(x) &&
    file.access(x, 4) == 0
}


#' Recursively Merge Two Objects (Last-Win Strategy)
#'
#' Merges two objects with the second taking precedence in case of conflicts.
#' Handles NULL values and recursive list merging.
#'
#' @param x First object (list or NULL)
#' @param y Second object (list or NULL). Takes precedence in merge.
#'
#' @return Merged object where conflicts favor `y` values
#'
#' @details
#' - If either object is NULL, returns the non-NULL one
#' - If both are named lists, recursively merges sub-lists (true deep merge)
#' - Otherwise, `y` completely replaces `x` (last wins)
#'
#' @keywords internal
#' @noRd
.merge_recursive <- function(x, y) {
  if (is.null(x)) return(y)
  if (is.null(y)) return(x)
  if (is.list(x) && is.list(y)) {
    # F16 guard (2026-12): names() of an UNNAMED list is NULL, so the
    # names-based union below would silently return an EMPTY list and drop
    # all content. Such lists now merge positionally (y wins on shared
    # positions); named merging keeps its exact previous semantics.
    x_nmf <- rlang::names2(x)   # "" for unnamed entries
    if (any(x_nmf == "") || any(rlang::names2(y) == "")) {
      n <- max(length(x), length(y))
      result <- vector("list", n)
      nm <- if (n <= length(x)) x_nmf else c(x_nmf, rep("", n - length(x)))
      y_nmf <- rlang::names2(y)
      for (i in seq_len(n)) {
        xi <- if (i <= length(x)) x[[i]] else NULL
        yi <- if (i <= length(y)) y[[i]] else NULL
        if (!is.null(yi) && i <= length(y) && y_nmf[i] != "" && (i > length(nm) || nm[i] == "")) nm[i] <- y_nmf[i]
        result[[i]] <- .merge_recursive(xi, yi)   # NULL-safe per base cases
      }
      if (any(nm != "")) names(result) <- nm       # keep fully-unnamed output unnamed
      return(result)
    }
    all_names <- union(names(x), names(y))
    result <- vector("list", length(all_names))
    names(result) <- all_names
    for (nm in all_names) {
      if (nm %in% names(y) && nm %in% names(x)) {
        result[[nm]] <- .merge_recursive(x[[nm]], y[[nm]])
      } else if (nm %in% names(y)) {
        result[[nm]] <- y[[nm]]
      } else {
        result[[nm]] <- x[[nm]]
      }
    }
    return(result)
  }
  y  # Last wins
}

#' Auto-Generate Unique Identifier
#'
#' Generates a unique ID with a given prefix by choosing the smallest
#' positive integer suffix that is not yet used. The returned identifier is
#' zero-padded to 4 digits (e.g. "style_0001").
#'
#' @param prefix Character. Prefix for the ID (e.g., "style_")
#' @param existing_list List. List of existing objects (uses names as existing IDs).
#'   NULL is treated as an empty list.
#'
#' @return Character. Unique identifier in format "<prefix><NNNN>" where N are digits.
#'
#' @examples
#' \dontrun{
#' # Internal utility examples (not exported):
#' .auto_id("style_", list())           # -> "style_0001"
#' .auto_id("style_", list(style_0001 = 1, style_0003 = 3)) # -> "style_0002"
#' }
#'
#' @keywords internal
#' @noRd
.auto_id <- function(prefix, existing_list) {
  # Handle NULL as empty list
  if (is.null(existing_list)) {
    existing_list <- list()
  }
  
  if (!is.list(existing_list)) {
    cli_abort("Internal error: existing_list must be a list or NULL in {.fn .auto_id}")
  }

  # Efficiently find the smallest positive integer suffix not already used for
  # names that exactly match the pattern <prefix><number>. This avoids probing
  # potentially many times and deterministically fills gaps (e.g. returns
  # "style_0002" when "style_0001" and "style_0003" exist).
  # Generated IDs are formatted with 4-digit zero-padding (e.g., 0001).

  nm <- names(existing_list)
  if (is.null(nm) || length(nm) == 0L) {
    return(paste0(prefix, sprintf("%04d", 1L)))
  }

  # Escape any regex metacharacters in prefix for safe pattern construction
  esc_prefix <- gsub("([\\.\\^\\$\\|\\(\\)\\[\\]\\{\\}\\*\\+\\?\\\\])", "\\\\\\1", prefix, perl = TRUE)
  # Pre-compile pattern with perl=TRUE for faster matching (10-15% performance gain)
  pattern <- paste0("^", esc_prefix, "([0-9]+)$")

  # Use perl=TRUE for optimized regex execution
  matches <- regexec(pattern, nm, perl = TRUE)
  captures <- regmatches(nm, matches)

  # Vectorized extraction of numeric suffixes
  nums <- vapply(captures, function(x) {
    if (length(x) >= 2L) as.integer(x[2L]) else NA_integer_
  }, integer(1L), USE.NAMES = FALSE)

  used <- nums[!is.na(nums) & nums > 0L]

  if (length(used) == 0L) {
    return(paste0(prefix, sprintf("%04d", 1L)))
  }

  # Pick smallest missing positive integer; this fills gaps rather than always
  # appending after the max (e.g., returns "style_0002" when 0001 and 0003 exist)
  candidate <- setdiff(seq_len(max(used) + 1L), used)[1L]
  paste0(prefix, sprintf("%04d", candidate))
}

## Internal: generate a stable hash from any number of R objects
#' Generate a stable short hash for arbitrary R objects
#'
#' Useful for creating reproducible identifiers from R objects used in caching
#' or metadata hashes internal to the package.
#'
#' @param ... R objects to include in the hash
#' \itemize{
#'   \item Arbitrary R objects that are serializable via base serialization (vectors, lists, data frames, atomic values).
#'   \item Avoid passing non-serializable objects (external pointers, open connections); behavior is undefined for such inputs.
#'   \item Typical usage: provide the spec object, associated data, or small metadata values to generate a reproducible short hash.
#' }
#' @return Character scalar of the first 16 hex characters of the hash
#' @keywords internal
#' @examples
#' \dontrun{
#' .generate_hash('a', 1, TRUE)
#' }
#' @noRd
.generate_hash <- function(...) {
  h <- digest::digest(
    list(...),
    algo = "xxhash64",
    serialize = TRUE
  )
  
  substr(h, 1, 16)
}

#' Guess Table Column Layout from Data Frame
#' 
#' Analyzes a data frame and generates initial column layout specifications.
#' Returns both format specs and width metadata for recalculation support.
#' 
#' @param df Data frame to analyze
#' @param missings Character string for missing value representation (default: "")
#'
#' @return List with two elements:
#'   - `$formats`: Named list of format specs (keyed by column name) with type, format, colWidth
#'   - `$metadata`: Named list of width metadata (keyed by column name) with unit, value, locked, auto_weight
#'
#' @keywords internal
#' @noRd
.guess_table_layout <- function(df, missings = "") {

  # ---- assertions ----
  checkmate::assert_data_frame(df, any.missing = TRUE)
  checkmate::assert_character(missings, len = 1, .var.name = "missings")

  # ---- configuration ----
  min_width_pct <- 5
  max_width_pct <- 60
  eps <- .Machine$double.eps^0.5

  n <- ncol(df)
  raw_widths <- numeric(n)
  result <- vector("list", n)
  metadata <- vector("list", n)

  # Deterministic sampling for width estimation on large datasets
  nrows <- nrow(df)
  sample_threshold <- 10000L
  if (nrows > sample_threshold) {
    sample_idx <- unique(as.integer(round(seq(1, nrows, length.out = sample_threshold))))
  } else {
    sample_idx <- seq_len(nrows)
  }

  # ---- helpers ----

  # scalar-per-cell validation
  is_scalar_value <- function(x) {
    if (is.null(x)) return(TRUE)
    if (length(x) != 1) return(FALSE)
    if (is.atomic(x)) return(TRUE)
    inherits(x, c("Date", "POSIXct", "POSIXlt"))
  }

  # integer detection by value
  is_integerish <- function(x) {
    x <- x[!is.na(x)]
    if (!length(x)) return(TRUE)
    all(abs(x - round(x)) < eps)
  }

  # decimal places detection (no scientific notation)
  decimal_places <- function(x) {
    x <- x[!is.na(x)]
    if (!length(x)) return(0)

    s <- format(x, scientific = FALSE, trim = TRUE)
    dp <- regexpr("\\.", s)
    has_dp <- dp > 0
    if (!any(has_dp)) return(0)

    max(
      nchar(
        substr(s[has_dp], dp[has_dp] + 1L, nchar(s[has_dp])),
        type = "width"
      )
    )
  }

  # UTF-8 visual width
  text_width <- function(x) {
    nchar(x, type = "width", allowNA = TRUE, keepNA = FALSE)
  }
 
  # longest line width (handles manual \n and basic HTML tags)
  max_line_width <- function(x) {
    # Normalize HTML markup for width calculation:
    # - Replace <p>, </p> and <br> tags with newline characters
    # - Strip all other HTML tags so only visible text contributes to width
    if (length(x)) {
      x <- as.character(x)
      # Treat <br>, <br/>, <br /> as line breaks
      x <- gsub("(?i)<\\s*br\\s*/?>", "\n", x, perl = TRUE)
      # Treat <p> and </p> (with optional attributes/whitespace) as line breaks
      x <- gsub("(?i)</?\\s*p\\b[^>]*>", "\n", x, perl = TRUE)
      # Remove any remaining tags (formatting etc.) from width calculation
      x <- gsub("(?i)<[^>]+>", "", x, perl = TRUE)
      # Collapse multiple newlines and trim leading/trailing newlines
      x <- gsub("\n{2,}", "\n", x, perl = TRUE)
      x <- gsub("^\n+|\n+$", "", x, perl = TRUE)
    }
 
    lines <- strsplit(x, "\n", fixed = TRUE)
    max(vapply(lines, function(l) {
      w <- text_width(l)
      if (length(w) == 0L) 0L else max(w)
    }, integer(1)))
  }

  # ---- main loop (column-wise, cache-friendly) ----
  # Optimization: Pre-vectorize type detection across all columns
  col_classes <- vapply(df, function(col) {
    paste(class(col), collapse = "/")
  }, character(1), USE.NAMES = FALSE)
  
  is_numeric_vec <- vapply(seq_len(n), function(i) {
    col <- df[[i]]
    is.numeric(col) && !inherits(col, c("Date", "POSIXct", "POSIXlt"))
  }, logical(1), USE.NAMES = FALSE)
  
  for (i in seq_len(n)) {
    col <- df[[i]]
    col_name <- names(df)[i]
    col_label <- attr(col, "label", exact = TRUE)

    # ---- scalar validation (fast fail) ----
    if (is.list(col)) {
      ok <- vapply(col, is_scalar_value, logical(1), USE.NAMES = FALSE)
      if (!all(ok)) {
        cli::cli_abort(
          "Column {.field {col_name}} contains non-scalar values and cannot be exported."
        )
      }
    }

    # ---- type detection (pre-computed) ----
    is_numeric <- is_numeric_vec[i]
    type <- if (is_numeric) "numeric" else "string"

    # ---- format guessing with caching ----
    cache_key <- NULL
    if (type == "numeric") {
      # Check cache for numeric format (based on integerish and decimal places)
      is_int <- is_integerish(col)
      dp <- if (!is_int) min(decimal_places(col), 4L) else 0L
      cache_key <- paste0("num_", is_int, "_", dp)
      
      if (exists(cache_key, envir = .format_spec_cache, inherits = FALSE)) {
        fmt <- get(cache_key, envir = .format_spec_cache, inherits = FALSE)
      } else {
        fmt <- if (is_int) "%d" else paste0("%.", dp, "f")
        assign(cache_key, fmt, envir = .format_spec_cache)
      }
    } else {
      fmt <- "%s"
    }

    # ---- render with vectorized operations (performance critical) ----
    # Use a deterministic sample for rendering/width estimation to limit cost
    col_sample <- if (length(sample_idx) > 0 && length(col) >= max(sample_idx)) col[sample_idx] else col
    if (length(col_sample) == 0) {
      # No data rows: use missing placeholder for width estimation
      rendered <- as.character(missings)
    } else {
      # Vectorized rendering
      rendered <- if (type == "numeric") {
        if (identical(fmt, "%d")) {
          # Ensure integer input for %d to avoid double-type formatting errors.
          sprintf(fmt, suppressWarnings(as.integer(round(col_sample))))
        } else {
          sprintf(fmt, col_sample)
        }
      } else {
        as.character(col_sample)
      }
    }

    # replace missings once (vectorized)
    rendered[is.na(rendered)] <- missings

    # ---- width estimation ----
    value_len <- max_line_width(rendered)
    name_len  <- max_line_width(col_name)
    label_len <- if (!is.null(col_label)) {
      max_line_width(as.character(col_label))
    } else {
      0L
    }

    raw_widths[i] <- max(value_len, name_len, label_len, 1L)

    result[[i]] <- list(
      type = type,
      format = fmt,
      missings = missings,
      colWidth = NA_character_
    )
  }

  # ---- width normalization ----
  pct <- raw_widths / sum(raw_widths) * 100

  pct <- pmax(pct, min_width_pct)
  pct <- pmin(pct, max_width_pct)

  pct <- pct / sum(pct) * 100
  pct_rounded <- round(pct, 1)

  # rounding drift correction
  drift <- 100 - sum(pct_rounded)
  if (abs(drift) >= 0.05) {
    idx <- which.max(pct_rounded)
    pct_rounded[idx] <- pct_rounded[idx] + drift
  }

  pct_chr <- sprintf("%.1f%%", pct_rounded)

  for (i in seq_len(n)) {
    result[[i]]$colWidth <- pct_chr[i]
    
    # Create metadata for this column
    metadata[[i]] <- list(
      unit       = "%",
      value      = pct_rounded[i],
      locked     = FALSE,
      auto_weight = pct_rounded[i]
    )
  }

  names(result) <- names(df)
  names(metadata) <- names(df)
  
  # Return both formats and metadata
  list(
    formats = result,
    metadata = metadata
  )
}


#' Recursively Remove Class Attributes from an Object
#' @param x R object (list or atomic) to unclass
#' @return R object with all class attributes removed
#' @keywords internal
#' @noRd 
.unclass_recursive <- function(x) {

  # Remove class only
  if (!is.null(class(x))) {
    class(x) <- NULL
  }

  # Recurse only into true lists
  if (is.list(x)) {
    x <- lapply(x, .unclass_recursive)
  }

  x
}

#' Parse colWidth String into Unit and Value
#'
#' Extracts the numeric value and unit from a colWidth string.
#' Handles patterns like "25.3%", "3.5cm", "10mm", "1in".
#'
#' @param colwidth_str Character string representing a column width
#'
#' @return List with `unit` and `value` elements, or NULL if parsing fails
#'
#' @keywords internal
#' @noRd
.parse_colwidth <- function(colwidth_str) {
  
  if (!is.character(colwidth_str) || length(colwidth_str) != 1) {
    return(NULL)
  }
  
  # Try to match pattern: <number><%|cm|mm|in|pt>
  # Matches strings like "25.3%", "3.5cm", "10mm", "1in"
  m <- regexec("^([0-9.]+)([a-z%]+)$", colwidth_str, ignore.case = TRUE)
  matches <- regmatches(colwidth_str, m)
  
  if (length(matches[[1]]) != 3) {
    return(NULL)
  }
  
  value_str <- matches[[1]][2]
  unit <- matches[[1]][3]
  
  # Try to convert value to numeric
  value <- suppressWarnings(as.numeric(value_str))
  
  if (!is.finite(value)) {
    return(NULL)
  }
  
  # Normalize unit to lowercase
  unit <- tolower(unit)
  
  return(list(unit = unit, value = value))
}

#' Validate Column Width Against Minimum Thresholds
#'
#' Checks if a proposed column width meets the minimum allowed value.
#' Minimums differ by unit:
#' - Relative widths (%): minimum 0.5%
#' - Fixed widths (cm): minimum 0.2cm
#' - Other fixed units (in, mm, pt): converted to equivalent cm and checked
#'
#' @param width_info List from `.parse_colwidth()` with `unit` and `value` fields
#' @param proposed_col_width_str Original width string for error messaging (e.g., "0.1%")
#'
#' @return Invisibly returns TRUE if valid. Throws cli_abort() if invalid.
#'
#' @keywords internal
#' @noRd
.validate_colwidth_minimum <- function(width_info, proposed_col_width_str) {
  
  unit <- tolower(width_info$unit)
  value <- width_info$value
  
  if (unit == "%") {
    min_width <- 0.5
    if (value < min_width) {
      cli_abort(c(
        "Column width {.str {proposed_col_width_str}} is below minimum allowed",
        x = "Relative widths must be at least {min_width}%",
        i = "Proposed: {value}%"
      ))
    }
  } else {
    # Fixed-unit widths: convert to cm and check minimum of 0.2cm
    min_width_cm <- 0.2
    
    # Convert to cm for comparison
    value_cm <- switch(unit,
      "cm" = value,
      "in" = value * 2.54,        # 1 inch = 2.54 cm
      "mm" = value / 10,          # 10 mm = 1 cm
      "pt" = value * (2.54 / 72), # 72 points = 1 inch
      value  # fallback to original if unknown unit
    )
    
    if (value_cm < min_width_cm) {
      # Display error in original units
      cli_abort(c(
        "Column width {.str {proposed_col_width_str}} is below minimum allowed",
        x = "Fixed-unit widths must be at least {min_width_cm}cm (~ 0.08in)",
        i = "Proposed: {value}{unit} (~ {format(round(value_cm, 2), nsmall = 2)}cm)"
      ))
    }
  }
  
  invisible(TRUE)
}

# Return width metadata in report order, restricted to visible columns.
.visible_colwidths <- function(spec) {
  visible <- !vapply(spec$columns, function(col) isFALSE(col$isVisible), logical(1))
  spec$.metadata$colWidths[names(spec$columns)[visible]]
}

.validate_relative_colwidth <- function(spec, changed_cols, auto_col_width) {
  widths <- .visible_colwidths(spec)
  locked <- vapply(widths, function(width) isTRUE(width$locked), logical(1))
  relative <- widths[locked & vapply(widths, function(width) {
    identical(width$unit, "%")
  }, logical(1))]
  locked_total <- sum(vapply(relative, function(width) width$value, numeric(1)))
  unlocked_count <- sum(!locked)
  min_width <- tfl_get_option("minColWidth")
  available <- 100 - locked_total
  required <- if (unlocked_count) unlocked_count * min_width else 0
  if (available + 1e-10 >= required ||
      (!length(relative) && !auto_col_width)) {
    return(invisible(TRUE))
  }

  changed_relative <- intersect(changed_cols, names(relative))
  heading <- if (length(changed_relative) == 1L) {
    "Cannot set column {.arg {changed_relative}} to {.str {spec$columns[[changed_relative]]$format$colWidth}}"
  } else {
    "Cannot apply column widths"
  }
  cli_abort(c(
    heading,
    x = "The percentage locks leave insufficient space for {unlocked_count} visible unlocked column{?s}.",
    i = "Percentage locks use {locked_total}% and the unlocked columns need {required}% total.",
    i = "Maximum combined percentage for locked columns: {100 - required}%."
  ))
}

#' Recalculate Column Widths Based on User Settings
#'
#' Implements the column width recalculation algorithm per spec in columns_width_recalc.txt.
#' When user locks column widths, remaining unlocked columns are normalized to fill the available space.
#' Locked columns (any unit) remain unchanged. Invisible columns (isVisible = FALSE) are excluded
#' from width calculations entirely.
#'
#' Only recalculates when:
#' 1. User has set colWidth via define_cols() (marked as locked=TRUE)
#' 2. autoColWidth option is TRUE
#'
#' @param spec TFL_spec object with columns and metadata
#'
#' @return Updated spec with recalculated column widths in both:
#'   - `spec$columns[[col_id]]$format$colWidth` (display strings like "25.3%")
#'   - `spec$.metadata$colWidths[[col_id]]` (metadata for future recalculations)
#'
#' The available percentage is distributed by automatic weight, subject to
#' the per-column reserve and rounding budget.
#'
#' @keywords internal
#' @noRd
.recalculate_col_widths <- function(spec) {
  
  widths <- .visible_colwidths(spec)
  locked <- vapply(widths, function(width) isTRUE(width$locked), logical(1))
  unlocked <- widths[!locked]
  if (!length(unlocked)) return(spec)

  locked_total <- sum(vapply(widths[locked], function(width) {
    if (identical(width$unit, "%")) width$value else 0
  }, numeric(1)))
  available <- max(0, 100 - locked_total)
  min_width <- tfl_get_option("minColWidth")
  weights <- vapply(unlocked, function(width) width$auto_weight, numeric(1))

  # Allocate in display units so rounding cannot undo the reserved minimum.
  # Use tenths when possible and finer units when a fractional reserve needs them.
  digits <- 1:12
  scale <- 10^digits
  budgets <- floor((available + 1e-10) * scale)
  floors <- ceiling((min_width - 1e-12) * scale)
  precision <- which(budgets >= length(unlocked) * floors)[1L]
  budget <- budgets[precision]
  floor_units <- floors[precision]

  free <- seq_along(weights)
  units <- rep(floor_units, length(weights))
  left <- budget
  while (length(free)) {
    share <- weights[free]
    if (sum(share) == 0) share[] <- 1
    provisional <- left * (share / sum(share))
    below_floor <- provisional < floor_units
    if (!any(below_floor) || all(below_floor)) {
      if (all(below_floor)) provisional[] <- floor_units
      rounded <- floor(provisional)
      extra <- as.integer(left - sum(rounded))
      if (extra > 0L) {
        largest_remainders <- head(order(provisional - rounded, decreasing = TRUE), extra)
        rounded[largest_remainders] <- rounded[largest_remainders] + 1
      }
      units[free] <- rounded
      break
    }
    left <- left - sum(below_floor) * floor_units
    free <- free[!below_floor]
  }

  for (i in seq_along(unlocked)) {
    cid <- names(unlocked)[i]
    value <- units[i] / scale[precision]
    spec$columns[[cid]]$format$colWidth <- sprintf("%.*f%%", digits[precision], value)
    spec$.metadata$colWidths[[cid]]$value <- value
  }

  spec
}
