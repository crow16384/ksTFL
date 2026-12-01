// kstfl/figure_refs.h — single source of truth for figure relationships.
//
// Before 2026-12 the figure rId numbering was duplicated across four loops
// (document.xml embeds, document.xml.rels, media ZIP entries, header/footer
// rId base) with two different rules: some loops counted EVERY Figure spec,
// others only specs with a resolved figure_path. A missing/deleted figure
// file therefore desynced rel targets from the actual ZIP media entries
// (finding F1), and extension handling disagreed between parts (F3).
//
// collect_figure_refs() computes the filtered, numbered set ONCE; all four
// consumers must derive from it. Media names use the lowercased extension,
// so [Content_Types].xml Defaults always match the files actually written.
//
// Copyright (c) 2026 I.Aleschenkov, V.Larchenko. GPL-3.0 License.

#ifndef KSTFL_FIGURE_REFS_H
#define KSTFL_FIGURE_REFS_H

#include "types.h"

#include <cctype>
#include <string>
#include <vector>

namespace kstfl {

/// One resolved Figure spec with its package-wide numbering.
struct FigureRef {
  std::string spec_key;   ///< spec key (map id used by document.xml)
  std::string rid;        ///< relationship id, e.g. "rId4"
  std::string ext_lower;  ///< lowercased media extension, e.g. "jpg"
  std::string media_name; ///< part name relative to word/, e.g. "image4.jpg"
  std::string src_path;   ///< resolved source file on disk
};

/// OPC content type for a lowercased image extension; "" for unknown.
inline const char *figure_content_type(const std::string &ext_lower) {
  if (ext_lower == "png") return "image/png";
  if (ext_lower == "jpg" || ext_lower == "jpeg") return "image/jpeg";
  if (ext_lower == "svg") return "image/svg+xml";
  return "";
}

/// Figure specs that actually resolve to a file, in spec order, numbered
/// rId4.. The first entry is rId4; header/footer relationship ids must start
/// after this set.
inline std::vector<FigureRef> collect_figure_refs(const TFLDocument &doc) {
  std::vector<FigureRef> out;
  int rid = 4;
  for (const auto &spec : doc.specs) {
    if (spec.document.doc_type != DocType::Figure) continue;
    if (spec.figure_path.empty()) continue; // unresolved -> no relationship at all
    std::string ext = "png";
    size_t dot = spec.figure_path.rfind('.');
    if (dot != std::string::npos) ext = spec.figure_path.substr(dot + 1);
    for (char &c : ext) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    FigureRef r;
    r.spec_key = spec.key;
    r.rid = "rId" + std::to_string(rid);
    r.ext_lower = ext;
    r.media_name = "image" + std::to_string(rid) + "." + ext;
    r.src_path = spec.figure_path;
    out.push_back(r);
    ++rid;
  }
  return out;
}

} // namespace kstfl

#endif // KSTFL_FIGURE_REFS_H
