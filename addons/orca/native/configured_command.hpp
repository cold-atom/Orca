// Runs one already-reviewed argv in a child-only working directory.
#ifndef _WIN32
#include <poll.h>
#include <signal.h>
#include <sys/wait.h>
#endif
#ifdef __APPLE__
#include <sys/sysctl.h>
#endif

namespace configured_command {

constexpr size_t output_limit = 48 * 1024;

struct Transcript {
    std::string tail;
    uint64_t dropped = 0;

    void append(const char *data, size_t length) {
        tail.append(data, length);
        if (tail.size() > output_limit) {
            const auto excess = tail.size() - output_limit;
            dropped += excess;
            tail.erase(0, excess);
        }
    }
    void send(const char *state, int64_t exit_code = -1) const {
        std::cout << "RESULT " << state << ' ' << exit_code << ' ' << tail.size() << ' ' << dropped << '\n';
        std::cout.write(tail.data(), static_cast<std::streamsize>(tail.size()));
    }
};

static std::string directory_probe(const std::string &directory) {
    return directory + (directory.back() == '/' ? "" : "/") + ".orca-command";
}

static bool protocol_line(std::string &line, size_t limit) {
    line.clear();
    char c;
    while (true) {
#ifdef _WIN32
        const auto count = _read(_fileno(stdin), &c, 1);
#else
        const auto count = read(STDIN_FILENO, &c, 1);
        if (count < 0 && errno == EINTR) continue;
#endif
        if (count != 1) return false;
        if (c == '\n') return true;
        if (static_cast<unsigned char>(c) < 32 || line.size() >= limit) return false;
        line += c;
    }
}

static bool bounded_number(const std::string &text, int minimum, int maximum, int &value) {
    if (text.empty() || text.size() > 4 || text.find_first_not_of("0123456789") != std::string::npos) return false;
    value = std::stoi(text);
    return value >= minimum && value <= maximum;
}

#ifdef _WIN32

struct Handle {
    HANDLE value = nullptr;
    ~Handle() { close(); }
    bool valid() const { return value && value != INVALID_HANDLE_VALUE; }
    void close() {
        if (valid()) CloseHandle(value);
        value = nullptr;
    }
};

static bool client_stopped() {
    DWORD available = 0;
    return !PeekNamedPipe(GetStdHandle(STD_INPUT_HANDLE), nullptr, 0, nullptr, &available, nullptr) || available != 0;
}

// CreateProcess has one command-line string; quote each argument for the
// standard Windows argv parser, including a trailing run of backslashes.
static std::wstring quoted(const std::wstring &argument) {
    std::wstring result = L"\"";
    size_t backslashes = 0;
    for (auto character : argument) {
        if (character == L'\\') { ++backslashes; continue; }
        if (character == L'"') result.append(backslashes + 1, L'\\');
        result.append(backslashes, L'\\');
        backslashes = 0;
        result += character;
    }
    result.append(backslashes * 2, L'\\');
    return result + L"\"";
}

static void execute(const std::vector<std::string> &argv, const std::string &directory, int seconds, Transcript &out) {
    asset_import::Paths work, executable;
    if (!work.open_parent(directory_probe(directory)) || !executable.open_parent(argv[0]) || client_stopped()) {
        out.send(client_stopped() ? "stopped" : "failed");
        return;
    }
    const auto command = executable.parent + executable.name;
    const auto attributes = GetFileAttributesW(command.c_str());
    if (attributes == INVALID_FILE_ATTRIBUTES || (attributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) {
        out.send("failed");
        return;
    }
    std::wstring command_line = quoted(asset_import::wide(argv[0]));
    for (size_t index = 1; index < argv.size(); ++index) {
        const auto argument = asset_import::wide(argv[index]);
        if (argument.empty() && !argv[index].empty()) { out.send("failed"); return; }
        command_line += L" " + quoted(argument);
    }
    SECURITY_ATTRIBUTES inheritance{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
    Handle reader, writer, null_input, job, child, thread;
    if (!CreatePipe(&reader.value, &writer.value, &inheritance, 128 * 1024) ||
        !SetHandleInformation(reader.value, HANDLE_FLAG_INHERIT, 0)) { out.send("failed"); return; }
    null_input.value = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
        &inheritance, OPEN_EXISTING, 0, nullptr);
    job.value = CreateJobObjectW(nullptr, nullptr);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (!null_input.valid() || !job.valid() || !SetInformationJobObject(job.value, JobObjectExtendedLimitInformation, &limits, sizeof(limits))) {
        out.send("failed");
        return;
    }
    // Only the two intentional child handles are inherited.
    STARTUPINFOEXW startup{};
    startup.StartupInfo.cb = sizeof(startup);
    startup.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    startup.StartupInfo.hStdInput = null_input.value;
    startup.StartupInfo.hStdOutput = writer.value;
    startup.StartupInfo.hStdError = writer.value;
    SIZE_T list_bytes = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &list_bytes);
    std::vector<unsigned char> list(list_bytes);
    startup.lpAttributeList = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(list.data());
    if (list.empty() || !InitializeProcThreadAttributeList(startup.lpAttributeList, 1, 0, &list_bytes)) {
        out.send("failed");
        return;
    }
    HANDLE inherited[]{null_input.value, writer.value};
    PROCESS_INFORMATION info{};
    auto working_directory = asset_import::wide(directory);
    for (auto &character : working_directory) {
        if (character == L'/') character = L'\\';
    }
    const bool launched = UpdateProcThreadAttribute(startup.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
        inherited, sizeof(inherited), nullptr, nullptr) && !client_stopped() &&
        CreateProcessW(command.c_str(), command_line.data(), nullptr, nullptr, TRUE,
            EXTENDED_STARTUPINFO_PRESENT | CREATE_SUSPENDED | CREATE_NO_WINDOW, nullptr, working_directory.c_str(),
            &startup.StartupInfo, &info);
    DeleteProcThreadAttributeList(startup.lpAttributeList);
    writer.close();
    if (!launched) { out.send(client_stopped() ? "stopped" : "failed"); return; }
    child.value = info.hProcess;
    thread.value = info.hThread;
    if (!AssignProcessToJobObject(job.value, child.value) || ResumeThread(thread.value) == static_cast<DWORD>(-1)) {
        TerminateProcess(child.value, 1);
        WaitForSingleObject(child.value, 2000);
        out.send("failed");
        return;
    }
    const auto drain = [&] {
        char buffer[8192];
        bool progress = false;
        for (int pass = 0; pass < 16; ++pass) {
            DWORD available = 0, count = 0;
            if (!PeekNamedPipe(reader.value, nullptr, 0, nullptr, &available, nullptr) || !available) break;
            const auto limit = available < sizeof(buffer) ? available : static_cast<DWORD>(sizeof(buffer));
            if (!ReadFile(reader.value, buffer, limit, &count, nullptr) || !count) break;
            out.append(buffer, count);
            progress = true;
        }
        return progress;
    };
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(seconds);
    const char *state = "exited";
    while (true) {
        const bool progress = drain();
        const auto waited = WaitForSingleObject(child.value, progress ? 0 : 1);
        if (waited == WAIT_OBJECT_0) break;
        if (waited != WAIT_TIMEOUT) { state = "failed"; break; }
        if (client_stopped()) { state = "stopped"; break; }
        if (std::chrono::steady_clock::now() >= deadline) { state = "timeout"; break; }
    }
    job.close(); // Also terminates subprocesses left behind after a natural exit.
    if (WaitForSingleObject(child.value, 2000) != WAIT_OBJECT_0) state = "unconfirmed";
    drain();
    DWORD code = 0;
    if (std::string(state) == "exited" && GetExitCodeProcess(child.value, &code)) out.send(state, static_cast<int64_t>(code));
    else out.send(std::string(state) == "exited" ? "unconfirmed" : state);
}

#else

static bool client_stopped() {
    pollfd client{STDIN_FILENO, POLLIN, 0};
    return poll(&client, 1, 0) > 0 && client.revents != 0;
}

static bool terminate_group(pid_t leader) {
    if (kill(-leader, SIGKILL) == 0 || errno == ESRCH) return true;
#ifdef __APPLE__
    if (errno == EPERM) {
        // Darwin may reject a signal when the group contains only zombies.
        // Require a complete, bounded process-group snapshot before accepting it.
        int query[] = {CTL_KERN, KERN_PROC, KERN_PROC_PGRP, leader};
        struct kinfo_proc members[64];
        size_t size = sizeof(members);
        if (sysctl(query, 4, members, &size, nullptr, 0) != 0 ||
            size > sizeof(members) || size % sizeof(members[0]) != 0) return false;
        bool found_leader = false;
        for (size_t index = 0; index < size / sizeof(members[0]); ++index) {
            const auto &process = members[index].kp_proc;
            if (process.p_stat != SZOMB) return false;
            if (process.p_pid == leader) found_leader = true;
        }
        return found_leader;
    }
#endif
    return false;
}

static void execute(const std::vector<std::string> &argv, const std::string &directory, int seconds, Transcript &out) {
    asset_import::Paths work, executable;
    struct stat file{};
    if (!work.open_parent(directory_probe(directory)) || !executable.open_parent(argv[0], nullptr, false) ||
        fstatat(executable.parent, executable.name.c_str(), &file, AT_SYMLINK_NOFOLLOW) ||
        !S_ISREG(file.st_mode) || !(file.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH))) {
        out.send("failed");
        return;
    }
    struct sigaction child_action{};
    child_action.sa_handler = SIG_DFL;
    sigemptyset(&child_action.sa_mask);
    if (sigaction(SIGCHLD, &child_action, nullptr)) { out.send("failed"); return; }
    std::vector<char *> arguments;
    for (const auto &arg : argv) arguments.push_back(const_cast<char *>(arg.c_str()));
    arguments.push_back(nullptr);
    int stream[2];
    int launch[2];
    if (client_stopped()) { out.send("stopped"); return; }
    if (pipe(stream)) { out.send("failed"); return; }
    if (pipe(launch)) {
        close(stream[0]); close(stream[1]); out.send("failed"); return;
    }
    if (fcntl(stream[0], F_SETFL, O_NONBLOCK) || fcntl(launch[1], F_SETFD, FD_CLOEXEC)) {
        close(stream[0]); close(stream[1]); close(launch[0]); close(launch[1]);
        out.send("failed"); return;
    }
    const auto child = fork();
    if (!child) {
        close(launch[0]);
        const auto launch_failed = [&] {
            const char marker = 1;
            while (write(launch[1], &marker, 1) < 0 && errno == EINTR) {}
            _exit(126);
        };
        const int null_input = open("/dev/null", O_RDONLY);
        if (setpgid(0, 0) || fchdir(work.parent) || null_input < 0 ||
            dup2(null_input, STDIN_FILENO) < 0 || dup2(stream[1], STDOUT_FILENO) < 0 ||
            dup2(stream[1], STDERR_FILENO) < 0) launch_failed();
        close(null_input);
        close(stream[0]);
        close(stream[1]);
        execv(arguments[0], arguments.data());
        launch_failed();
    }
    close(stream[1]);
    close(launch[1]);
    if (child < 0) { close(stream[0]); close(launch[0]); out.send("failed"); return; }
    setpgid(child, child); // The child repeats this before it can execute.
    bool output_open = true;
    const auto drain = [&] {
        char buffer[8192];
        for (int pass = 0; pass < 8; ++pass) {
            const auto count = read(stream[0], buffer, sizeof(buffer));
            if (!count) output_open = false;
            if (count <= 0) break;
            out.append(buffer, static_cast<size_t>(count));
        }
    };
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(seconds);
    const char *state = "exited";
    while (true) {
        if (output_open) drain();
        siginfo_t observed{};
        if (waitid(P_PID, static_cast<id_t>(child), &observed, WEXITED | WNOHANG | WNOWAIT)) {
            if (errno == EINTR) continue;
            state = "unconfirmed";
            break;
        }
        if (observed.si_pid == child) break;
        if (client_stopped()) { state = "stopped"; break; }
        if (std::chrono::steady_clock::now() >= deadline) { state = "timeout"; break; }
        // Wake as soon as output or Stop is available. Each drain is
        // bounded so a continuously writable child cannot delay cancellation.
        pollfd activity[]{{STDIN_FILENO, POLLIN, 0}, {output_open ? stream[0] : -1, POLLIN, 0}};
        poll(activity, 2, 10);
    }
    // Keep the leader unreaped until termination so its group identity cannot
    // be reused. A deliberately detached POSIX child is outside this group.
    if (std::string(state) != "unconfirmed" && !terminate_group(child)) state = "unconfirmed";
    const auto settle_deadline = std::chrono::steady_clock::now() + std::chrono::seconds(2);
    int status = 0;
    pid_t reaped;
    do {
        reaped = waitpid(child, &status, WNOHANG);
        if (reaped < 0 && errno != EINTR) break;
        if (reaped == child) break;
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    } while (std::chrono::steady_clock::now() < settle_deadline);
    drain();
    close(stream[0]);
    // A successful exec closes the writer. After reaping the leader the pipe
    // contains either the launch-failure marker or EOF, even if it forked later.
    ssize_t launch_status = 0;
    if (reaped == child) {
        char marker;
        do { launch_status = read(launch[0], &marker, 1); } while (launch_status < 0 && errno == EINTR);
    }
    close(launch[0]);
    if (reaped != child) out.send("unconfirmed");
    else if (std::string(state) != "exited") out.send(state);
    else if (launch_status > 0) out.send("failed");
    else if (launch_status < 0) out.send("unconfirmed");
    else if (WIFEXITED(status)) out.send("exited", WEXITSTATUS(status));
    else out.send("signalled");
}

#endif

static int run() {
    std::string directory, executable, timeout, count;
    int seconds = 0, argc = 0;
    Transcript out;
    if (!protocol_line(directory, 4096) || directory.empty() || !protocol_line(executable, 4096) ||
        executable.empty() || !protocol_line(timeout, 4) || !bounded_number(timeout, 5, 300, seconds) ||
        !protocol_line(count, 2) || !bounded_number(count, 0, 32, argc)) {
        out.send("failed");
        return 0;
    }
    std::vector<std::string> argv{executable};
    size_t total = 0;
    for (int index = 0; index < argc; ++index) {
        std::string argument;
        if (!protocol_line(argument, 2048)) { out.send("failed"); return 0; }
        total += argument.size();
        if (total > 8192) { out.send("failed"); return 0; }
        argv.push_back(argument);
    }
    execute(argv, directory, seconds, out);
    return 0;
}

} // namespace configured_command
