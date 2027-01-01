/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "util/outputFiles.h"

#include "util/diagnosticEngine.h"
#include "util/path.h"

#include <chrono>
#include <fstream>

namespace ark::es2panda::util {
namespace fs = std::filesystem;

OutputFiles::~OutputFiles()
{
    std::error_code ec;
    for (auto const &[target, entry] : files_) {
        fs::remove(entry.directory / "new", ec);
        if (!entry.keepBackup) {
            fs::remove(entry.directory / "old", ec);
        }
        fs::remove(entry.directory, ec);
    }
}

void OutputFiles::RegisterInput(std::string_view path)
{
    // Programs supplied in memory may have synthetic paths.
    std::error_code ec;
    auto input = fs::canonical(path, ec);
    if (!ec) {
        inputs_.insert(std::move(input));
    }
}

void OutputFiles::RegisterSource(const Path &source)
{
#ifdef PANDA_TARGET_WINDOWS
    // _fullpath makes paths absolute but does not resolve symbolic links.
    RegisterInput(source.GetPath().Utf8());
#else
    auto path = source.GetAbsolutePath().Utf8();
    if (!path.empty()) {
        inputs_.emplace(path);
    }
#endif
}

std::string OutputFiles::Stage(const std::string &path)
{
    // The source dumper deliberately sends unwanted bytecode to the null device.
    if (path == "/dev/null") {
        return path;
    }
    std::error_code ec;
    fs::path name(path);
    if (!name.has_filename()) {
        diagnostics_.LogDiagnostic(diagnostic::FILE_OPEN_FAILED, DiagnosticMessageParams {path});
        return {};
    }
    auto parent = name.has_parent_path() ? name.parent_path() : fs::path(".");
    fs::create_directories(parent, ec);
    if (!ec) {
        parent = fs::canonical(parent, ec);
    }
    auto target = parent / name.filename();
    if (!ec && files_.count(target) != 0) {
        diagnostics_.LogDiagnostic(diagnostic::DUPLICATE_OUTPUT, DiagnosticMessageParams {path});
        return {};
    }
    if (!ec) {
        auto status = fs::symlink_status(target, ec);
        if (status.type() == fs::file_type::not_found) {
            ec.clear();
        } else if (!fs::is_regular_file(status)) {
            diagnostics_.LogDiagnostic(diagnostic::FILE_OPEN_FAILED, DiagnosticMessageParams {path});
            return {};
        }
    }

    // Only use a directory we created. Keeping it on the target filesystem
    // lets the final renames replace complete files, including large ABCs.
    while (!ec) {
        auto id = std::chrono::steady_clock::now().time_since_epoch().count();
        auto directory = parent / (".arkc-" + std::to_string(id));
        if (fs::create_directory(directory, ec)) {
            files_.emplace(target, Entry {directory});
            fs::permissions(directory, fs::perms::owner_all, ec);
            if (!ec) {
                return (directory / "new").string();
            }
        }
    }
    diagnostics_.LogDiagnostic(diagnostic::FILE_OPEN_FAILED, DiagnosticMessageParams {path});
    return {};
}

bool OutputFiles::Write(const std::string &path, std::string_view contents)
{
    auto temporary = Stage(path);
    if (temporary.empty()) {
        return false;
    }
    std::ofstream out(temporary, std::ios::binary);
    if (!out) {
        diagnostics_.LogDiagnostic(diagnostic::FILE_OPEN_FAILED, DiagnosticMessageParams {path});
        return false;
    }
    out.write(contents.data(), contents.size());
    out.close();
    if (!out) {
        diagnostics_.LogDiagnostic(diagnostic::FILE_WRITE_FAILED, DiagnosticMessageParams {path});
        return false;
    }
    return true;
}

void OutputFiles::Rollback()
{
    for (auto &[target, entry] : files_) {
        if (!entry.installed) {
            break;
        }
        std::error_code ec;
        if (entry.backedUp) {
            auto backup = entry.directory / "old";
            fs::rename(backup, target, ec);
            if (ec) {
                entry.keepBackup = true;
                diagnostics_.LogDiagnostic(diagnostic::OUTPUT_RESTORE_FAILED,
                                           DiagnosticMessageParams {target.string(), backup.string()});
            }
        } else {
            fs::remove(target, ec);
            if (ec) {
                diagnostics_.LogDiagnostic(diagnostic::INCOMPLETE_OUTPUT_REMOVAL_FAILED,
                                           DiagnosticMessageParams {target.string()});
            }
        }
    }
}

bool OutputFiles::Publish()
{
    if (diagnostics_.CompilationFailed()) {
        return false;
    }
    // A project can discover an input after an earlier unit staged the same path.
    for (auto const &[target, entry] : files_) {
        if (inputs_.count(target) != 0) {
            diagnostics_.LogDiagnostic(diagnostic::OUTPUT_OVERWRITES_INPUT, DiagnosticMessageParams {target.string()});
            return false;
        }
    }
    for (auto &[target, entry] : files_) {
        std::error_code ec;
        auto status = fs::symlink_status(target, ec);
        if (status.type() == fs::file_type::not_found) {
            ec.clear();
        } else if (fs::is_regular_file(status)) {
            // Preserve ordinary access bits, never propagate setuid or setgid to a new file.
            constexpr auto ACCESS = fs::perms::owner_all | fs::perms::group_all | fs::perms::others_all;
            fs::permissions(entry.directory / "new", status.permissions() & ACCESS, ec);
            if (!ec) {
                // Keep the old file visible until its replacement is complete.
                auto backup = entry.directory / "old";
                fs::create_hard_link(target, backup, ec);
                if (ec) {
                    fs::copy_file(target, backup, ec);
                }
                entry.backedUp = !ec;
            }
        } else if (!ec) {
            ec = std::make_error_code(std::errc::file_exists);
        }
        if (!ec) {
            fs::rename(entry.directory / "new", target, ec);
        }
        if (ec) {
            diagnostics_.LogDiagnostic(diagnostic::OUTPUT_PUBLICATION_FAILED,
                                       DiagnosticMessageParams {target.string(), ec.message()});
            Rollback();
            return false;
        }
        entry.installed = true;
    }
    for (auto &action : onPublish_) {
        action();
    }
    return true;
}

}  // namespace ark::es2panda::util
