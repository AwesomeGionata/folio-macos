#pragma once
#include <sys/stat.h>
inline const timespec &modifiedTime(const struct stat &s) {
#ifdef __APPLE__
    return s.st_mtimespec;
#else
    return s.st_mtim;
#endif
}
