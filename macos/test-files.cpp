// Run against real Cocoa and the current account's Trash. Only the randomly
// named fixture is moved; the test never empties Trash or changes file handlers.
#include "fileops.h"
#include <QGuiApplication>
#include <QFile>
#include <QTemporaryDir>
#include <QThread>
#include <QElapsedTimer>
#include <QStandardPaths>
#include <QDir>
#include <cstdio>

static void check(bool ok, const QString &message) {
    if (!ok) qFatal("%s", qPrintable(message));
}
int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    app.setQuitOnLastWindowClosed(false);
    QStandardPaths::setTestModeEnabled(true);
    QTemporaryDir home(QDir::homePath() + "/folio-qa-XXXXXX");
    check(home.isValid(), "Temporary directory unavailable");
    FileOps ops;
    QString problem;
    QObject::connect(&ops, &FileOps::failed, [&](const QString &e){ problem = e; });
    const QString dest = home.filePath("destination");
    check(ops.createFolder(home.path(), "destination").isEmpty(), "Could not create folder");
    check(QFileInfo(dest).isDir(), "New Folder failed");
    QFile src(home.filePath("source ü.txt"));
    check(src.open(QIODevice::WriteOnly) && src.write("original bytes") == 14, "Writing fixture");
    src.close();
    ops.copy({src.fileName()});
    ops.paste(dest);
    QElapsedTimer timer; timer.start();
    while (FileOps::hasPendingOperations() && timer.elapsed() < 10000) {
        app.processEvents();
        QThread::msleep(10);
    }
    QFile copy(QDir(dest).filePath("source ü.txt"));
    check(copy.open(QIODevice::ReadOnly) && copy.readAll() == "original bytes", "Paste failed: " + problem);
    copy.close();
    const QString renamed = QDir(dest).filePath("renamed.txt");
    check(ops.rename(copy.fileName(), "renamed.txt").isEmpty(), "Could not rename copy");
    check(QFileInfo::exists(renamed) && QFileInfo::exists(src.fileName()), "Rename failed");
    check(!ops.appsFor(renamed).isEmpty(), "macOS provided no Open With handlers for a text file");
    const QString trashed = FileOps::trashOne(renamed, &problem);
    check(!trashed.isEmpty() && !QFileInfo::exists(renamed), "Trash failed: " + problem);
    check(FileOps::originalPath(trashed) == renamed, "Trash lost original path");
    check(FileOps::restoreOne(trashed, &problem) == renamed, "Put Back failed: " + problem);
    QFile restored(renamed);
    check(restored.open(QIODevice::ReadOnly) && restored.readAll() == "original bytes", "Put Back lost file data");
    puts("Passed New Folder, clipboard copy/paste, Unicode filenames, rename, Open With, native Trash and Put Back.");
}
