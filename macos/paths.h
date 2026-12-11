#pragma once
#include <QCoreApplication>
#include <QDir>
#include <QStandardPaths>

class QWindow;

namespace MacPaths {
void hideTitleBar(QWindow *window);
void setNativeAppearance(bool light);
// Keep the managed app's runtime state inside its install. A standalone copy has
// a separate profile, even when both are installed on the same Mac.
inline QString managedRoot() {
    const QString root = QDir::homePath() + "/.omarchyfy";
    return QCoreApplication::applicationDirPath() == root + "/apps/Folio.app/Contents/MacOS" ? root : QString();
}
inline QString data() {
    const QString root = managedRoot();
    return root.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/org.omarchyfy.Folio"
                          : root + "/preferences/folio";
}
inline QString cache() {
    const QString root = managedRoot();
    return root.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + "/org.omarchyfy.Folio"
                          : root + "/cache/folio";
}
}
