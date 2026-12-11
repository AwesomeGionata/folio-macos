#pragma once
#include <QString>
inline QString archiveTool() {
#ifdef Q_OS_MACOS
    return QStringLiteral("/usr/bin/tar"); // macOS ships libarchive bsdtar here.
#else
    return QStringLiteral("bsdtar");
#endif
}
