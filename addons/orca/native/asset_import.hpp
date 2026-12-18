// Fixed local asset transfer and reviewed text publication over private stdin.
#include <cerrno>
#include <cstdint>
#include <vector>
#ifndef _WIN32
#include <dirent.h>
#endif

namespace asset_import {

constexpr size_t byte_limit = 32 * 1024 * 1024;
constexpr size_t text_limit = 32 * 1024;
constexpr size_t text_chunk = 2048;

static bool safe_component(const std::string &name) {
    return !name.empty() && name != "." && name != ".." &&
           name.find_first_of("\\:*?\"<>|") == std::string::npos;
}

static bool split(const std::string &path, size_t start, std::vector<std::string> &parts) {
    while (start < path.size()) {
        const auto end = path.find('/', start);
        auto part = path.substr(start, end == std::string::npos ? end : end - start);
        if (!safe_component(part)) return false;
        parts.push_back(part);
        if (end == std::string::npos) return true;
        start = end + 1;
    }
    return false;
}

#ifdef _WIN32

static std::wstring wide(const std::string &text) {
    const int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(), static_cast<int>(text.size()), nullptr, 0);
    if (count <= 0) return {};
    std::wstring result(count, L'\0');
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(), static_cast<int>(text.size()), result.data(), count)) return {};
    return result;
}

struct Paths {
    std::vector<HANDLE> directories;
    std::wstring parent;
    std::wstring name;
    ~Paths() {
        for (const auto handle : directories) CloseHandle(handle);
    }
    bool open_parent(const std::string &path, const Paths *excluded = nullptr) {
        if (path.size() < 4 || path[1] != ':' || path[2] != '/' ||
            !((path[0] >= 'A' && path[0] <= 'Z') || (path[0] >= 'a' && path[0] <= 'z'))) return false;
        std::vector<std::string> parts;
        if (!split(path, 3, parts)) return false;
        BY_HANDLE_FILE_INFORMATION project{};
        if (excluded && !GetFileInformationByHandle(excluded->directories.back(), &project)) return false;
        parent = L"\\\\?\\" + wide(path.substr(0, 2)) + L"\\";
        for (size_t i = 0; i < parts.size(); ++i) {
            // Do not share deletion while verifying and using the chain.
            const auto handle = CreateFileW(parent.c_str(), FILE_READ_ATTRIBUTES,
                FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING,
                FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
            if (handle == INVALID_HANDLE_VALUE) return false;
            directories.push_back(handle);
            BY_HANDLE_FILE_INFORMATION info{};
            if (!GetFileInformationByHandle(handle, &info) ||
                !(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ||
                (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) return false;
            if (excluded && info.dwVolumeSerialNumber == project.dwVolumeSerialNumber &&
                info.nFileIndexHigh == project.nFileIndexHigh && info.nFileIndexLow == project.nFileIndexLow) return false;
            const auto component = wide(parts[i]);
            if (component.empty() || component.back() == L'.' || component.back() == L' ') return false;
            if (i + 1 == parts.size()) name = component;
            else parent += component + L"\\";
        }
        return true;
    }
};

static bool read_source(const Paths &source, std::vector<char> &bytes) {
    const auto file = CreateFileW((source.parent + source.name).c_str(), GENERIC_READ, FILE_SHARE_READ,
        nullptr, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
    if (file == INVALID_HANDLE_VALUE) return false;
    BY_HANDLE_FILE_INFORMATION info{};
    const bool valid = GetFileType(file) == FILE_TYPE_DISK && GetFileInformationByHandle(file, &info) &&
        !(info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)) &&
        !info.nFileSizeHigh && info.nFileSizeLow > 0 && info.nFileSizeLow <= byte_limit;
    DWORD received = 0;
    if (valid) bytes.resize(info.nFileSizeLow);
    const bool ok = valid && ReadFile(file, bytes.data(), info.nFileSizeLow, &received, nullptr) &&
        received == info.nFileSizeLow;
    CloseHandle(file);
    return ok;
}

static const char *install(const Paths &destination, const std::string &, const std::string &token, const std::vector<char> &bytes, const Paths *project = nullptr) {
    const bool asset = project == nullptr;
    const auto target = destination.parent + destination.name;
    if (asset && GetFileAttributesW((target + L".import").c_str()) != INVALID_FILE_ATTRIBUTES) return "COLLISION";
    const auto stage = destination.parent + L".orca_tmp_" + wide(token);
    const auto file = CreateFileW(stage.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) return "WRITE";
    DWORD written = 0;
    const auto count = static_cast<DWORD>(bytes.size());
    const bool ready = (bytes.empty() || (WriteFile(file, bytes.data(), count, &written, nullptr) && count == written)) && FlushFileBuffers(file);
    CloseHandle(file);
    const bool sidecar = asset && GetFileAttributesW((target + L".import").c_str()) != INVALID_FILE_ATTRIBUTES;
    if (ready && !sidecar && MoveFileExW(stage.c_str(), target.c_str(), MOVEFILE_WRITE_THROUGH)) return "OK";
    const DWORD failure = GetLastError();
    if (!DeleteFileW(stage.c_str())) return "CLEANUP";
    return ready && (sidecar || failure == ERROR_ALREADY_EXISTS || failure == ERROR_FILE_EXISTS ||
        GetFileAttributesW(target.c_str()) != INVALID_FILE_ATTRIBUTES) ? "COLLISION" : "WRITE";
}

#else

struct Paths {
    int parent = -1;
    std::string name;
    ~Paths() {
        if (parent >= 0) close(parent);
    }
    bool open_parent(const std::string &path, const Paths *excluded = nullptr) {
        if (path.empty() || path.front() != '/') return false;
        std::vector<std::string> parts;
        if (!split(path, 1, parts) || parts.empty()) return false;
        parent = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        if (parent < 0 || (excluded && same_parent(*excluded))) return false;
        for (size_t i = 0; i + 1 < parts.size(); ++i) {
            int next = openat(parent, parts[i].c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
            if (next < 0) return false;
            close(parent);
            parent = next;
            if (excluded && same_parent(*excluded)) return false;
        }
        name = parts.back();
        return true;
    }
    bool same_parent(const Paths &other) const {
        struct stat lhs{}, rhs{};
        return !fstat(parent, &lhs) && !fstat(other.parent, &rhs) && lhs.st_dev == rhs.st_dev && lhs.st_ino == rhs.st_ino;
    }
};

static bool read_source(const Paths &source, std::vector<char> &bytes) {
    struct stat entry{};
    if (fstatat(source.parent, source.name.c_str(), &entry, AT_SYMLINK_NOFOLLOW) || !S_ISREG(entry.st_mode)) return false;
    const int file = openat(source.parent, source.name.c_str(), O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (file < 0) return false;
    struct stat initial{}, final{};
    bool ok = !fstat(file, &initial) && S_ISREG(initial.st_mode) && initial.st_dev == entry.st_dev &&
        initial.st_ino == entry.st_ino && initial.st_size > 0 &&
        static_cast<uint64_t>(initial.st_size) <= byte_limit;
    if (ok) {
        bytes.resize(static_cast<size_t>(initial.st_size));
        size_t offset = 0;
        while (offset < bytes.size()) {
            const auto received = read(file, bytes.data() + offset, bytes.size() - offset);
            if (received < 0 && errno == EINTR) continue;
            if (received <= 0) break;
            offset += static_cast<size_t>(received);
        }
        ok = offset == bytes.size() && !fstat(file, &final) && initial.st_size == final.st_size;
#ifdef __APPLE__
        ok = ok && initial.st_ctimespec.tv_sec == final.st_ctimespec.tv_sec &&
            initial.st_ctimespec.tv_nsec == final.st_ctimespec.tv_nsec;
#else
        ok = ok && initial.st_ctim.tv_sec == final.st_ctim.tv_sec && initial.st_ctim.tv_nsec == final.st_ctim.tv_nsec;
#endif
    }
    close(file);
    return ok;
}

static const char *install(const Paths &destination, const std::string &output, const std::string &token, const std::vector<char> &bytes, const Paths *project = nullptr) {
    const bool asset = project == nullptr;
    struct stat existing{};
    const auto sidecar = destination.name + ".import";
    if (asset && (!fstatat(destination.parent, sidecar.c_str(), &existing, AT_SYMLINK_NOFOLLOW) || errno != ENOENT)) return "COLLISION";
    const auto stage = ".orca_tmp_" + token;
    const int file = openat(destination.parent, stage.c_str(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, asset ? 0666 : 0600);
    if (file < 0) return "WRITE";
    size_t offset = 0;
    while (offset < bytes.size()) {
        const auto written = write(file, bytes.data() + offset, bytes.size() - offset);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) break;
        offset += static_cast<size_t>(written);
    }
    const bool ready = offset == bytes.size() && !fsync(file);
    const bool closed = !close(file);
    Paths current;
    const bool still_bound = current.open_parent(output, project) && destination.same_parent(current);
    // linkat has create-if-absent semantics; POSIX rename would overwrite.
    const bool sidecar_found = asset && (!fstatat(destination.parent, sidecar.c_str(), &existing, AT_SYMLINK_NOFOLLOW) || errno != ENOENT);
    const bool installed = ready && closed && still_bound && !sidecar_found && !linkat(destination.parent, stage.c_str(),
        destination.parent, destination.name.c_str(), 0);
    const int failure = errno;
    if (unlinkat(destination.parent, stage.c_str(), 0)) return installed ? "OK_CLEANUP" : "CLEANUP";
    if (installed) return "OK";
    if (!still_bound) return "DESTINATION";
    return ready && closed && (sidecar_found || failure == EEXIST) ? "COLLISION" : "WRITE";
}

#endif

static int run() {
    std::thread([] {
        std::this_thread::sleep_for(std::chrono::seconds(45));
        std::_Exit(3);
    }).detach();
    std::string input, output, token, decision;
    if (!read_line(input, true) || !read_line(output, true) || !read_line(token) ||
        input.size() > 4096 || output.size() > 4096 || token.size() != 32 ||
        token.find_first_not_of("0123456789abcdef") != std::string::npos) return 1;
    std::vector<char> bytes;
    {
        Paths source;
        if (!source.open_parent(input) || !read_source(source, bytes)) {
            std::cout << "SOURCE\n";
            return 0;
        }
    }
    Paths destination;
    if (!destination.open_parent(output)) {
        std::cout << "DESTINATION\n";
        return 0;
    }
    std::cout << "DATA " << bytes.size() << '\n';
    std::cout.write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
    std::cout.flush();
    if (!read_line(decision) || decision != "commit") return 0;
#ifndef _WIN32
    Paths current;
    if (!current.open_parent(output) || !destination.same_parent(current)) {
        std::cout << "DESTINATION\n";
        return 0;
    }
#endif
    std::cout << install(destination, output, token, bytes) << '\n';
    return 0;
}

static bool text_filename(const std::string &output) {
    auto name = output.substr(output.find_last_of('/') + 1);
    for (auto &c : name) if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
    const auto dot = name.find_last_of('.');
    const auto extension = dot == std::string::npos ? "" : name.substr(dot + 1);
    if (dot != std::string::npos && dot != 0 && extension != "md" && extension != "txt") return false;
#ifdef _WIN32
    const auto stem = name.substr(0, name.find('.'));
    if (stem == "con" || stem == "prn" || stem == "aux" || stem == "nul" || stem == "conin$" || stem == "conout$" ||
        (stem.size() == 4 && (stem.compare(0, 3, "com") == 0 || stem.compare(0, 3, "lpt") == 0) &&
         stem[3] >= '0' && stem[3] <= '9')) return false;
#endif
    return true;
}

static int save_text() {
    std::thread([] {
        std::this_thread::sleep_for(std::chrono::seconds(30));
        std::_Exit(3);
    }).detach();
    std::string output, root, token, length, decision;
    if (!read_line(output, true) || !read_line(root, true) || !read_line(token) || !read_line(length) ||
        output.size() > 1024 || !text_filename(output) || token.size() != 32 ||
        token.find_first_not_of("0123456789abcdef") != std::string::npos ||
        length.empty() || length.size() > 5 || length.find_first_not_of("0123456789") != std::string::npos) return 1;
    const auto size = static_cast<size_t>(std::stoul(length));
    if (size > text_limit) return 1;
    Paths project;
    if (root.empty() || !project.open_parent(root + (root.back() == '/' ? "" : "/") + ".orca-root")) {
        std::cout << "PROJECT\n";
        return 0;
    }
    Paths destination;
    if (!destination.open_parent(output, &project)) {
        std::cout << "DESTINATION\n";
        return 0;
    }
    std::vector<char> bytes(size);
    std::cout << "READY\n" << std::flush;
    for (size_t offset = 0; offset < size;) {
        const auto remaining = size - offset;
        const auto count = remaining < text_chunk ? remaining : text_chunk;
        if (!std::cin.read(bytes.data() + offset, static_cast<std::streamsize>(count))) return 1;
        offset += count;
        std::cout << "NEXT\n" << std::flush;
    }
    if (!read_line(decision) || decision != "commit") return 0;
    std::cout << install(destination, output, token, bytes, &project) << '\n';
    return 0;
}

struct ReferenceSearch {
    std::string query;
    size_t entries = 0;
    size_t matches = 0;
    bool partial = false;
    const std::chrono::steady_clock::time_point deadline =
        std::chrono::steady_clock::now() + std::chrono::seconds(4);

    bool visit(const std::string &name) {
        if (++entries > 2048 || matches >= 40 || std::chrono::steady_clock::now() >= deadline) {
            partial = true;
            return false;
        }
        return !name.empty() && name.front() != '.' && safe_component(name) &&
            name.find_first_of("\r\n\t") == std::string::npos;
    }
    static std::string lower_ascii(std::string text) {
        for (auto &character : text) {
            if (character >= 'A' && character <= 'Z') character += 'a' - 'A';
        }
        return text;
    }
    void match(const std::string &relative) {
        const auto dot = relative.rfind('.');
        if (dot == std::string::npos || relative.size() > 512) return;
        const auto extension = lower_ascii(relative.substr(dot + 1));
        if (extension != "png" && extension != "jpg" && extension != "jpeg" && extension != "webp" &&
            extension != "wav" && extension != "ogg" && extension != "mp3" && extension != "ttf" &&
            extension != "otf" && extension != "glb") return;
        if (!query.empty() && lower_ascii(relative).find(query) == std::string::npos) return;
        ++matches;
        std::cout << "FILE " << relative << '\n';
    }

#ifdef _WIN32
    void scan(const std::string &absolute, const std::string &prefix, int depth) {
        Paths paths;
        if (!paths.open_parent(absolute + "/.orca-scan")) { partial = true; return; }
        WIN32_FIND_DATAW entry{};
        const auto find = FindFirstFileW((paths.parent + L"*").c_str(), &entry);
        if (find == INVALID_HANDLE_VALUE) {
            if (GetLastError() != ERROR_FILE_NOT_FOUND) partial = true;
            return;
        }
        bool more = true;
        do {
            const int length = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, entry.cFileName, -1, nullptr, 0, nullptr, nullptr);
            std::string name(length > 0 ? length : 0, '\0');
            if (length > 0) {
                WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, entry.cFileName, -1, name.data(), length, nullptr, nullptr);
                name.pop_back();
            }
            if (!visit(name) || (entry.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) continue;
            const auto relative = prefix + name;
            if (entry.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
                if (depth < 8 && relative.size() < 512) scan(absolute + "/" + name, relative + "/", depth + 1);
                else partial = true;
            } else if (!(entry.dwFileAttributes & FILE_ATTRIBUTE_DEVICE)) match(relative);
        } while (entries <= 2048 && matches < 40 && std::chrono::steady_clock::now() < deadline &&
            (more = FindNextFileW(find, &entry) != 0));
        if (!more && GetLastError() != ERROR_NO_MORE_FILES) partial = true;
        FindClose(find);
    }
#else
    void scan(int parent, const std::string &prefix, int depth) {
        const int opened = openat(parent, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        if (opened < 0) { partial = true; return; }
        DIR *handle = fdopendir(opened);
        if (!handle) { close(opened); partial = true; return; }
        while (entries <= 2048 && matches < 40 && std::chrono::steady_clock::now() < deadline) {
            errno = 0;
            const auto entry = readdir(handle);
            if (!entry) {
                if (errno) partial = true;
                break;
            }
            const std::string name(entry->d_name);
            if (!visit(name)) continue;
            struct stat info{};
            if (fstatat(opened, name.c_str(), &info, AT_SYMLINK_NOFOLLOW)) { partial = true; continue; }
            const auto relative = prefix + name;
            if (S_ISDIR(info.st_mode)) {
                if (depth >= 8 || relative.size() >= 512) { partial = true; continue; }
                const int next = openat(opened, name.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
                if (next < 0) { partial = true; continue; }
                scan(next, relative + "/", depth + 1);
                close(next);
            } else if (S_ISREG(info.st_mode)) match(relative);
        }
        closedir(handle);
    }
#endif
};

static int search_references() {
    std::thread([] {
        std::this_thread::sleep_for(std::chrono::seconds(8));
        std::_Exit(3);
    }).detach();
    std::string root, query;
    if (!read_line(root, true) || !read_line(query, true) || root.size() > 4096 || query.size() > 512) return 1;
    Paths paths;
    if (!paths.open_parent(root + "/.orca-scan")) { std::cout << "UNAVAILABLE\n"; return 0; }
    ReferenceSearch search;
    search.query = ReferenceSearch::lower_ascii(query);
#ifdef _WIN32
    search.scan(root, "", 0);
#else
    search.scan(paths.parent, "", 0);
#endif
    if (search.partial || search.entries > 2048 || search.matches >= 40 ||
        std::chrono::steady_clock::now() >= search.deadline) std::cout << "PARTIAL\n";
    else std::cout << "OK\n";
    return 0;
}

} // namespace asset_import
