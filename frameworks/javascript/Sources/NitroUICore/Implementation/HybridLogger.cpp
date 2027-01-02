#include <NitroUICore/HybridLogger.hpp>

#if __APPLE__
#include <os/log.h>
#else
#include <cstdio>
#include <cstdlib>
#include <sys/stat.h>
#include <unistd.h>
#endif

namespace margelo::nitro::core {

#if __APPLE__

namespace {

  // A script's message is the application's own text, so none of it is
  // redacted.
  void write(os_log_type_t type, const std::string& message) {
    static const os_log_t log = os_log_create("cloud.bitmeadow.javascript", "console");
    os_log_with_type(log, type, "%{public}s", message.c_str());
  }

} // namespace

void HybridLogger::debug(const std::string& message) {
  write(OS_LOG_TYPE_DEBUG, message);
}

void HybridLogger::info(const std::string& message) {
  write(OS_LOG_TYPE_INFO, message);
}

void HybridLogger::warn(const std::string& message) {
  write(OS_LOG_TYPE_DEFAULT, message);
}

void HybridLogger::error(const std::string& message) {
  write(OS_LOG_TYPE_ERROR, message);
}

#else

namespace {

  // systemd names the stream it connected to the journal by device and
  // inode. Only there does a line's level prefix mean anything.
  bool journalReadsStandardError() {
    const char* stream = std::getenv("JOURNAL_STREAM");
    struct stat status;
    unsigned long long device = 0, inode = 0;
    return stream != nullptr && std::sscanf(stream, "%llu:%llu", &device, &inode) == 2 && fstat(STDERR_FILENO, &status) == 0 &&
           status.st_dev == device && status.st_ino == inode;
  }

  // One write for the line, so lines from several threads do not mix. The
  // journal reads each line's syslog level from its prefix.
  void write(const char* level, const std::string& message) {
    static const bool journal = journalReadsStandardError();
    std::string line = journal ? level : "";
    line += message;
    line += '\n';
    std::fwrite(line.data(), 1, line.size(), stderr);
  }

} // namespace

void HybridLogger::debug(const std::string& message) {
  write("<7>", message);
}

void HybridLogger::info(const std::string& message) {
  write("<6>", message);
}

void HybridLogger::warn(const std::string& message) {
  write("<4>", message);
}

void HybridLogger::error(const std::string& message) {
  write("<3>", message);
}

#endif

} // namespace margelo::nitro::core
