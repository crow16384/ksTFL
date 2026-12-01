// kstfl/docx_page.cpp — per-page content emission for DocxEmitter

#include "docx_emitter.h"
#include "inline_parser.h"
#include <Rcpp.h>

namespace kstfl {

// ---------------------------------------------------------------------------
// F6 fix (2026-12): single-pass, longest-first #ByGroupX substitution.
// ---------------------------------------------------------------------------

void substitute_bygroup_placeholders(std::string &line, const std::vector<std::string> &values) {
  for (size_t n = values.size(); n-- > 0;) { // descending: #ByGroup10 before #ByGroup1
    const std::string placeholder = "#ByGroup" + std::to_string(n + 1);
    const std::string &value = values[n];
    size_t pos = 0;
    while ((pos = line.find(placeholder, pos)) != std::string::npos) {
      line.replace(pos, placeholder.size(), value);
      pos += value.size(); // never rescan inserted text (was: infinite loop
    }                      // when a group value contained its own placeholder)
  }
}

// ---------------------------------------------------------------------------
// Page furniture emission (headers, footers, TOC, section properties)
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// emit_page: a single page's content for a spec
// ---------------------------------------------------------------------------

void DocxEmitter::emit_page(XmlWriter &w, const TFLSpec &spec, const PageSlice &page, const HorizontalSegment &segment,
                            const std::vector<LogicalRow> &rows, const HeaderGrid &header_grid,
                            const StyleResolver &resolver, const std::vector<ParsedCell> &parsed_titles,
                            const std::vector<TocHeadingEntry> &toc_headings) const {

  // NOTE: Document headers/footers are no longer emitted in the page body.
  // They are placed in separate word/headerN.xml and word/footerN.xml parts
  // and referenced via <w:sectPr> section properties.

  if (config_.verbose) {
    Rcpp::Rcerr << "[ksTFL] emit_page: page_num=" << page.page_number << " first_row=" << page.first_row
                << " last_row=" << page.last_row << " has_titles=" << page.has_titles
                << " has_subtitles=" << page.has_subtitles << " is_first=" << page.is_first_page
                << " is_last=" << page.is_last_page << "\n";
    if (page.first_row < rows.size() && !rows[page.first_row].cells.empty()) {
      Rcpp::Rcerr << "[ksTFL]   first_row cells:";
      for (size_t ci = 0; ci < rows[page.first_row].cells.size() && ci < 4; ++ci) {
        Rcpp::Rcerr << " [" << ci << "]='" << rows[page.first_row].cells[ci].text.substr(0, 20) << "'";
      }
      Rcpp::Rcerr << "\n";
    }
  }

  // 1. Titles (on first page, or repeated per spec §13.6)
  //    Each add_title() call is a separate TextGroup → separate paragraph.
  //    Within a group, text elements become soft line breaks (<w:br/>).
  //    Per-group font styles are preserved via styleRef.
  if (page.has_titles && !spec.titles.empty()) {
    StyleDef title_style = resolver.resolve_title_style();

    // Emit each title group as one paragraph with soft breaks between elements.
    for (size_t gi = 0; gi < spec.titles.size(); ++gi) {
      const auto &group = spec.titles[gi];
      StyleDef style = title_style;
      for (const auto &ref : group.style_refs) {
        const StyleDef *ref_style = resolver.find_style(ref);
        if (ref_style) { style.merge_from(*ref_style); }
      }

      // Stamp exact line height so Word uses same height as paginator
      stamp_exact_line_height(style);

      // Use precomputed per-group combined parsed title.
      const auto &parsed = parsed_titles[gi];

      std::optional<std::string> toc_style_id;
      if (page.is_first_page && segment.segment_index == 0 && group.toc_level > 0) {
        toc_style_id = find_toc_heading_style_id(toc_headings, style, group.toc_level);
      }

      if (parsed.paragraphs.empty()) {
        w.start_element("w:p");
        if (toc_style_id.has_value()) {
          w.start_element("w:pPr");
          w.element_with_attr("w:pStyle", "w:val", toc_style_id.value());
          w.end_element();
        } else if (style.paragraph.has_value()) {
          emit_para_props(w, style.paragraph.value());
        }
        w.end_element();
      } else {
        for (size_t pi = 0; pi < parsed.paragraphs.size(); ++pi) {
          w.start_element("w:p");
          if (pi == 0 && toc_style_id.has_value()) {
            w.start_element("w:pPr");
            w.element_with_attr("w:pStyle", "w:val", toc_style_id.value());
            w.end_element();
          } else if (style.paragraph.has_value()) {
            emit_para_props(w, style.paragraph.value());
          }
          emit_parsed_paragraph_runs(w, parsed.paragraphs[pi], style);
          w.end_element(); // w:p
        }
      }
    }
  }

  // 2. Subtitles
  if (page.has_subtitles && !spec.subtitles.empty()) {
    StyleDef sub_style = resolver.resolve_subtitle_style();

    // Deep-copy subtitles and substitute #ByGroupX placeholders (F6 fix:
    // shared, single-pass, longest-first substitution helper).
    std::vector<TextGroup> resolved_subtitles = spec.subtitles;
    for (auto &group : resolved_subtitles) {
      for (auto &line : group.text) { substitute_bygroup_placeholders(line, page.dynamic_subtitle_values); }
    }

    // Emit each resolved subtitle group as one paragraph with soft breaks.
    // For groups with toc_level > 0:
    //   - Static subtitles (no #ByGroupX in original): TC only on first page.
    //   - Dynamic subtitles (contain #ByGroupX in original): TC on every page
    //     so each distinct group value gets its own TOC entry.
    // In both cases, TC is restricted to segment 0 to avoid duplicate TOC
    // entries when isColBreak splits the table into multiple segments.
    for (size_t gi = 0; gi < resolved_subtitles.size(); ++gi) {
      const auto &group = resolved_subtitles[gi];
      StyleDef style = sub_style;
      for (const auto &ref : group.style_refs) {
        const StyleDef *ref_style = resolver.find_style(ref);
        if (ref_style) style.merge_from(*ref_style);
      }
      stamp_exact_line_height(style);

      // Combine text elements with <br> and parse once (matching measurement path).
      std::string combined;
      for (size_t i = 0; i < group.text.size(); ++i) {
        if (i > 0) combined += "<br>";
        combined += group.text[i];
      }
      ParsedCell parsed = parse_inline_markup(combined);

      std::optional<std::string> sub_toc_style_id;
      if (group.toc_level > 0) {
        bool is_dynamic = false;
        for (const auto &orig_line : spec.subtitles[gi].text) {
          if (orig_line.find("#ByGroup") != std::string::npos) {
            is_dynamic = true;
            break;
          }
        }
        bool use_toc_heading = (is_dynamic || page.is_first_page) && segment.segment_index == 0;
        if (use_toc_heading) { sub_toc_style_id = find_toc_heading_style_id(toc_headings, style, group.toc_level); }
      }

      if (parsed.paragraphs.empty()) {
        w.start_element("w:p");
        if (sub_toc_style_id.has_value()) {
          w.start_element("w:pPr");
          w.element_with_attr("w:pStyle", "w:val", sub_toc_style_id.value());
          w.end_element();
        } else if (style.paragraph.has_value()) {
          emit_para_props(w, style.paragraph.value());
        }
        w.end_element();
      } else {
        for (size_t pi = 0; pi < parsed.paragraphs.size(); ++pi) {
          w.start_element("w:p");
          if (pi == 0 && sub_toc_style_id.has_value()) {
            w.start_element("w:pPr");
            w.element_with_attr("w:pStyle", "w:val", sub_toc_style_id.value());
            w.end_element();
          } else if (style.paragraph.has_value()) {
            emit_para_props(w, style.paragraph.value());
          }
          emit_parsed_paragraph_runs(w, parsed.paragraphs[pi], style);
          w.end_element(); // w:p
        }
      }
    }
  }

  // 3. Table (for Table docType)
  if (spec.document.doc_type == DocType::Table && spec.document.has_data) {
    emit_table(w, spec, page, segment, rows, header_grid, resolver);
  }

  // 4. Footnotes (if this page should show them per footnote_place strategy)
  if (page.has_footnotes && !spec.footnotes.empty()) {
    StyleDef fn_style = resolver.resolve_footnote_style();
    emit_text_groups(w, spec.footnotes, fn_style, resolver, toc_headings);
  }
}

} // namespace kstfl
