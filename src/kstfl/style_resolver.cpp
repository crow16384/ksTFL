// kstfl/style_resolver.cpp — Style merging and resolution implementation
//
// Copyright (c) 2026 I.Aleschenkov, V.Larchenko. GPL-3.0 License.

#include "style_resolver.h"
#include <algorithm>
#include <array>
#include <format>
#include <limits>
#include <string_view>
#include <unordered_map>

namespace kstfl {

StyleResolver::StyleResolver(const StylesTemplate &tmpl, const StyleMap &spec_styles)
    : tmpl_(tmpl), spec_styles_(spec_styles) {}

// ---------------------------------------------------------------------------
// Page config resolution
// ---------------------------------------------------------------------------

PageConfig StyleResolver::resolve_page_config(const TFLSpec &spec) const {
  PageConfig result = tmpl_.page; // Start with template defaults
  if (spec.has_page_override) {
    const auto &ovr = spec.page_override;
    // Apply only explicitly specified fields (partial override)
    if (ovr.size.has_value()) result.size = *ovr.size;
    if (ovr.orientation.has_value()) result.orientation = *ovr.orientation;
    // Merge margins — apply only explicitly specified fields (including zero)
    const auto &mo = spec.margin_overrides;
    static constexpr std::array<std::pair<std::optional<Length> PageMarginsOverride::*, Length PageMargins::*>, 6>
        margin_fields = {{{&PageMarginsOverride::top, &PageMargins::top},
                          {&PageMarginsOverride::bottom, &PageMargins::bottom},
                          {&PageMarginsOverride::left, &PageMargins::left},
                          {&PageMarginsOverride::right, &PageMargins::right},
                          {&PageMarginsOverride::header_distance, &PageMargins::header_distance},
                          {&PageMarginsOverride::footer_distance, &PageMargins::footer_distance}}};
    for (const auto &[src, dst] : margin_fields) {
      if ((mo.*src).has_value()) result.margins.*dst = *(mo.*src);
    }
  }
  return result;
}

// ---------------------------------------------------------------------------
// Table width resolution
// ---------------------------------------------------------------------------

Length StyleResolver::resolve_table_width(const TFLSpec &spec, Length usable_width) const {
  if (spec.document.content_width_raw.has_value()) {
    return Length::parse(*spec.document.content_width_raw, usable_width.emu);
  }
  // Default: full usable width
  return usable_width;
}

// ---------------------------------------------------------------------------
// Column width resolution
// ---------------------------------------------------------------------------

void StyleResolver::resolve_column_widths(TFLSpec &spec, Length table_width) const {
  if (table_width.emu <= 0) {
    throw RenderError(std::format("Table '{}': content width must be positive", spec.key));
  }
  auto &columns = spec.columns;

  // Invisible columns get zero width; skip them in distribution.
  for (auto &col : columns) {
    if (!col.is_visible) { col.resolved_width = Length{0}; }
  }

  // Pass 1: resolve fixed-unit columns (cm, in, mm, pt) first so we know
  // how much space they consume before applying percentage columns.
  int64_t fixed_total = 0;
  std::string flexible_columns;
  auto add_width = [&](int64_t &total, Length width) {
    constexpr int64_t limit = std::numeric_limits<int64_t>::max() - EMU_PER_TWIP;
    if (width.emu < 0 || width.emu > limit - total) {
      throw RenderError(std::format("Table '{}': column widths are outside the supported range", spec.key));
    }
    total += width.emu;
  };
  for (auto &col : columns) {
    if (!col.is_visible) continue;
    const auto &raw = col.format.col_width_raw;
    if (raw && !raw->ends_with('%')) {
      col.resolved_width = Length::parse(*raw, table_width.emu);
      add_width(fixed_total, col.resolved_width);
    } else {
      if (!flexible_columns.empty()) flexible_columns += ", ";
      flexible_columns += col.id;
    }
  }

  const int64_t pct_reference = std::max<int64_t>(0, table_width.emu - fixed_total);
  if (pct_reference == 0 && !flexible_columns.empty()) {
    throw RenderError(std::format(
        "Table '{}': fixed columns use {:.3f} in of the {:.3f} in content width, "
        "leaving no width for columns: {}",
        spec.key, Length{fixed_total}.to_in(), table_width.to_in(), flexible_columns));
  }

  // Pass 2: resolve percentage columns against the remaining space.
  int64_t pct_total = 0;
  size_t unspecified_count = 0;
  for (auto &col : columns) {
    if (!col.is_visible) continue;
    if (!col.format.col_width_raw.has_value()) {
      unspecified_count++;
      continue;
    }
    const std::string &raw = *col.format.col_width_raw;
    bool is_percent = (!raw.empty() && raw.back() == '%');
    if (is_percent) {
      col.resolved_width = Length::parse(raw, pct_reference);
      add_width(pct_total, col.resolved_width);
    }
  }

  // Distribute any remaining width among visible columns with no explicit
  // width.
  int64_t explicit_total = fixed_total;
  add_width(explicit_total, Length{pct_total});
  const int64_t remaining = std::max<int64_t>(0, pct_reference - pct_total);

  if (unspecified_count > 0) {
    int64_t per_col = remaining / static_cast<int64_t>(unspecified_count);
    int64_t leftover = remaining - per_col * static_cast<int64_t>(unspecified_count);
    bool first = true;
    for (auto &col : columns) {
      if (!col.is_visible) continue;
      if (!col.format.col_width_raw.has_value()) {
        col.resolved_width = Length{per_col + (first ? leftover : 0)};
        first = false;
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Style lookup
// ---------------------------------------------------------------------------

const StyleDef *StyleResolver::find_style(const std::string &id) const {
  // Spec styles are the only source of named/user-defined styles.
  // Template styles (default, tableHeader, etc.) are accessed as struct
  // fields by the resolve_*() methods, not via string lookup.
  auto it = spec_styles_.find(id);
  if (it != spec_styles_.end()) return &it->second;
  return nullptr;
}

StyleDef StyleResolver::apply_style_ref(const StyleDef &base, const std::string &ref) const {
  const StyleDef *found = find_style(ref);
  if (found) {
    StyleDef result = base;
    result.merge_from(*found);
    return result;
  }
  return base;
}

void StyleResolver::apply_style_ref_inplace(StyleDef &target, const std::string &ref) const {
  const StyleDef *found = find_style(ref);
  if (found) { target.merge_from(*found); }
}

// ---------------------------------------------------------------------------
// Header cell style (cascade per spec §6.5)
// ---------------------------------------------------------------------------

StyleDef StyleResolver::resolve_header_cell_style(const ColumnSpec &col, const StubColumn *stub) const {
  // 1. Template default text style
  StyleDef result = tmpl_.text_styles.default_style;

  // 2. Region style: tableHeader
  result.merge_from(tmpl_.text_styles.table_header);

  // 3. Template header row defaults
  if (tmpl_.table_style.header_row.has_value()) { result.merge_from(*tmpl_.table_style.header_row); }

  // 4. Structural: allHeaders (non-overridable in template, but here applied
  // early)
  if (tmpl_.table_style.structural.all_headers.has_value()) {
    result.merge_from(*tmpl_.table_style.structural.all_headers);
  }

  // 5. Column labelStyleRef
  if (col.label_style_ref.has_value()) { apply_style_ref_inplace(result, *col.label_style_ref); }

  // 6. Stub labelStyleRef
  if (stub && stub->label_style_ref.has_value()) { apply_style_ref_inplace(result, *stub->label_style_ref); }

  apply_cell_defaults_valign(result);
  return result;
}

// ---------------------------------------------------------------------------
// Body cell style (cascade per spec §6.4 + §6.5)
// ---------------------------------------------------------------------------

StyleDef StyleResolver::resolve_body_cell_style(const ColumnSpec &col, const std::optional<std::string> &row_style_ref,
                                                const std::optional<std::string> &merge_style_ref,
                                                const std::optional<std::string> &addrow_style_ref,
                                                bool is_addrow) const {
  // 1. Template default
  StyleDef result = tmpl_.text_styles.default_style;

  // 2. Region style: tableBody
  result.merge_from(tmpl_.text_styles.table_body);

  // 3. Template body row defaults
  if (tmpl_.table_style.body_row.has_value()) { result.merge_from(*tmpl_.table_style.body_row); }

  // 4. Structural: tableBody
  if (tmpl_.table_style.structural.table_body.has_value()) {
    result.merge_from(*tmpl_.table_style.structural.table_body);
  }

  // 5. Column valueStyleRef — skip for synthetic (addrow) rows:
  //    addrow cells carry their own styleRef and should not inherit
  //    column-specific formatting like indent_2.
  if (!is_addrow && col.format.value_style_ref.has_value()) {
    apply_style_ref_inplace(result, *col.format.value_style_ref);
  }

  // 6. Row style action (from styleRows)
  if (row_style_ref.has_value()) { apply_style_ref_inplace(result, *row_style_ref); }

  // 7. Merge styleRef
  if (merge_style_ref.has_value()) { apply_style_ref_inplace(result, *merge_style_ref); }

  // 8. Add-row styleRef
  if (addrow_style_ref.has_value()) { apply_style_ref_inplace(result, *addrow_style_ref); }

  apply_cell_defaults_valign(result);
  return result;
}

// ---------------------------------------------------------------------------
// Base header style (template cascade only — no column/stub refs)
// ---------------------------------------------------------------------------

StyleDef StyleResolver::resolve_base_header_style() const {
  // 1. Template default text style
  StyleDef result = tmpl_.text_styles.default_style;

  // 2. Region style: tableHeader
  result.merge_from(tmpl_.text_styles.table_header);

  // 3. Template header row defaults
  if (tmpl_.table_style.header_row.has_value()) { result.merge_from(*tmpl_.table_style.header_row); }

  // 4. Structural: allHeaders
  if (tmpl_.table_style.structural.all_headers.has_value()) {
    result.merge_from(*tmpl_.table_style.structural.all_headers);
  }

  apply_cell_defaults_valign(result);
  return result;
}

// ---------------------------------------------------------------------------
// cellDefaults.vertical_alignment (F04d): the LOWEST-precedence template valign.
// Applied last and only when nothing above set an explicit value.
// ---------------------------------------------------------------------------

void StyleResolver::apply_cell_defaults_valign(StyleDef &result) const {
  if (!tmpl_.table_style.default_cell_vertical_alignment.has_value()) return;
  if (!result.table_style.has_value()) { result.table_style = TableCellProps{}; }
  auto &va = result.table_style->vertical_alignment;
  if (!va.has_value()) va = tmpl_.table_style.default_cell_vertical_alignment;
}

// ---------------------------------------------------------------------------
// Content style resolvers
// ---------------------------------------------------------------------------

StyleDef StyleResolver::resolve_content_style(const StyleDef &region_base,
                                              const std::vector<std::string> &style_refs) const {
  StyleDef result = tmpl_.text_styles.default_style;
  result.merge_from(region_base);
  for (const auto &ref : style_refs) {
    apply_style_ref_inplace(result, ref);
  }
  return result;
}

StyleDef StyleResolver::resolve_title_style(const std::vector<std::string> &style_refs) const {
  return resolve_content_style(tmpl_.text_styles.titles, style_refs);
}

StyleDef StyleResolver::resolve_subtitle_style(const std::vector<std::string> &style_refs) const {
  return resolve_content_style(tmpl_.text_styles.subtitles, style_refs);
}

StyleDef StyleResolver::resolve_footnote_style(const std::vector<std::string> &style_refs) const {
  return resolve_content_style(tmpl_.text_styles.footnotes, style_refs);
}

StyleDef StyleResolver::resolve_doc_header_style() const {
  StyleDef result = tmpl_.text_styles.default_style;
  result.merge_from(tmpl_.text_styles.doc_header);
  return result;
}

StyleDef StyleResolver::resolve_doc_footer_style() const {
  StyleDef result = tmpl_.text_styles.default_style;
  result.merge_from(tmpl_.text_styles.doc_footer);
  return result;
}

StyleDef StyleResolver::resolve_body_text_style(const std::optional<std::string> &custom_ref) const {
  StyleDef result = tmpl_.text_styles.default_style;
  if (custom_ref.has_value()) { apply_style_ref_inplace(result, *custom_ref); }
  return result;
}

StyleDef StyleResolver::resolve_toc_title_style() const {
  StyleDef result = tmpl_.text_styles.default_style;
  result.merge_from(tmpl_.text_styles.toc_title);
  return result;
}

StyleDef StyleResolver::resolve_toc_entry_style() const {
  StyleDef result = tmpl_.text_styles.default_style;
  result.merge_from(tmpl_.text_styles.toc_entry);
  return result;
}

StyleDef StyleResolver::resolve_figure_caption_style(const std::vector<std::string> &style_refs) const {
  StyleDef result = tmpl_.text_styles.default_style;

  const StyleDef *base = find_template_text_style(tmpl_.figure_style.caption_text_style_ref);
  if (base) {
    result.merge_from(*base);
  } else {
    result.merge_from(tmpl_.text_styles.figure_caption);
  }

  for (const auto &ref : style_refs) {
    apply_style_ref_inplace(result, ref);
  }
  return result;
}

const StyleDef *StyleResolver::find_template_text_style(const std::string &key) const {
  static const std::unordered_map<std::string_view, StyleDef TextStyles::*> map{
      {"default", &TextStyles::default_style},       {"docHeader", &TextStyles::doc_header},
      {"docFooter", &TextStyles::doc_footer},        {"titles", &TextStyles::titles},
      {"subtitles", &TextStyles::subtitles},         {"footnotes", &TextStyles::footnotes},
      {"tableHeader", &TextStyles::table_header},    {"tableBody", &TextStyles::table_body},
      {"tocTitle", &TextStyles::toc_title},          {"tocEntry", &TextStyles::toc_entry},
      {"figureCaption", &TextStyles::figure_caption}};
  auto it = map.find(key);
  return (it != map.end()) ? &(tmpl_.text_styles.*(it->second)) : nullptr;
}

} // namespace kstfl
