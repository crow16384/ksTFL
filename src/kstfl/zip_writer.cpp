// kstfl/zip_writer.cpp — ZIP file packaging for DOCX output
//
// Uses classic minizip (from zlib) for ZIP creation.
//
// Copyright (c) 2026 I.Aleschenkov, V.Larchenko. GPL-3.0 License.

#include "zip_writer.h"
#include "types.h"

#include <cstring>
#include <filesystem>
#include <fstream>
#include <vector>

namespace kstfl {

// ---------------------------------------------------------------------------
// Constructor
// ---------------------------------------------------------------------------

ZipWriter::ZipWriter(const std::string &path) : target_path_(path), tmp_path_(path + ".tmp") {
  zip_handle_ = zipOpen(tmp_path_.c_str(), APPEND_STATUS_CREATE);
  if (!zip_handle_) { throw RenderError("Failed to open ZIP file for writing: " + path); }
}

// ---------------------------------------------------------------------------
// Destructor
// ---------------------------------------------------------------------------

ZipWriter::~ZipWriter() {
  if (!closed_ && zip_handle_) {
    try {
      finish(false);   // destructor path: finalize the handle, NEVER publish
    } catch (...) {
      // Suppress exceptions in destructor
    }
  }
  // F11: an unfinished/failed package must not survive anywhere — best-effort
  // remove the staging file (final path is only ever created by a rename in
  // a successful close()).
  if (!final_ok_) {
    std::error_code ec;
    std::filesystem::remove(tmp_path_, ec);
  }
}

// ---------------------------------------------------------------------------
// Helper: write raw bytes to a fresh ZIP entry
// ---------------------------------------------------------------------------

static void write_entry(zipFile zf, const std::string &entry_path, const void *data, size_t size) {
  zip_fileinfo fi;
  std::memset(&fi, 0, sizeof(fi));

  int err = zipOpenNewFileInZip(zf, entry_path.c_str(), &fi, nullptr, 0, // extra field (local)
                                nullptr, 0,                              // extra field (global)
                                nullptr,                                 // comment
                                Z_DEFLATED, Z_DEFAULT_COMPRESSION);
  if (err != ZIP_OK) { throw RenderError("Failed to open ZIP entry: " + entry_path); }

  if (size > 0) {
    err = zipWriteInFileInZip(zf, data, static_cast<unsigned>(size));
    if (err != ZIP_OK) {
      zipCloseFileInZip(zf);
      throw RenderError("Failed to write ZIP entry: " + entry_path);
    }
  }

  err = zipCloseFileInZip(zf);
  if (err != ZIP_OK) { throw RenderError("Failed to close ZIP entry: " + entry_path); }
}

// ---------------------------------------------------------------------------
// Add a text entry
// ---------------------------------------------------------------------------

void ZipWriter::add_entry(const std::string &entry_path, const std::string &content) {
  if (closed_) { throw RenderError("Cannot add entry to closed ZIP file"); }
  write_entry(zip_handle_, entry_path, content.data(), content.size());
}

// ---------------------------------------------------------------------------
// Add a binary entry (for images)
// ---------------------------------------------------------------------------

void ZipWriter::add_binary_entry(const std::string &entry_path, const std::vector<uint8_t> &content) {
  if (closed_) { throw RenderError("Cannot add entry to closed ZIP file"); }
  write_entry(zip_handle_, entry_path, content.data(), content.size());
}

// ---------------------------------------------------------------------------
// Add file from disk
// ---------------------------------------------------------------------------

void ZipWriter::add_file(const std::string &entry_path, const std::string &file_path) {
  // F11: must be a regular file. On network filesystems an ifstream over a
  // DIRECTORY opens and tellg() returns a huge positive pseudo-size, so the
  // buffer allocation below would die with std::bad_alloc instead of a
  // diagnostic — check the type first.
  std::error_code fec;
  if (!std::filesystem::is_regular_file(file_path, fec)) {
    throw RenderError("Not a regular file for ZIP inclusion: " + file_path);
  }

  std::ifstream ifs(file_path, std::ios::binary | std::ios::ate);
  if (!ifs) { throw RenderError("Cannot read file for ZIP inclusion: " + file_path); }

  // F11: validate stream size (tellg() == -1 for directories/error state)
  // and require the full payload to be read; a short read was silently
  // embedded before.
  const std::streamoff size = ifs.tellg();
  if (size < 0) { throw RenderError("Cannot determine size of file for ZIP inclusion: " + file_path); }
  ifs.seekg(0);

  std::vector<uint8_t> data(static_cast<size_t>(size));
  if (size > 0) {
    ifs.read(reinterpret_cast<char *>(data.data()), size);
    if (ifs.gcount() != size) { throw RenderError("Short read of file for ZIP inclusion: " + file_path); }
  }
  ifs.close();

  add_binary_entry(entry_path, data);
}

// ---------------------------------------------------------------------------
// Close
// ---------------------------------------------------------------------------

void ZipWriter::close() {
  if (closed_) return;
  closed_ = true;
  finish(true);
}

void ZipWriter::finish(bool publish) {
  if (zip_handle_) {
    int err = zipClose(zip_handle_, nullptr);
    zip_handle_ = nullptr;
    if (err != ZIP_OK) { throw RenderError("Failed to finalize ZIP file (error " + std::to_string(err) + ")"); }
  }
  if (!publish) { return; }

  // F11: publish atomically — only a fully written central directory gets
  // renamed onto the final target.
  std::error_code ec;
  std::filesystem::rename(tmp_path_, target_path_, ec);
  if (ec) {
    std::error_code rm;
    std::filesystem::remove(tmp_path_, rm);
    throw RenderError("Failed to place ZIP at target: " + target_path_ + " (" + ec.message() + ")");
  }
  final_ok_ = true;
}

} // namespace kstfl
