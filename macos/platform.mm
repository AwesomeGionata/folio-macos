#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#include "fileops.h"
#include "foldermodel.h"
#include "mounter.h"
#include "paths.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDesktopServices>
#include <QFileInfo>
#include <QPointer>
#include <QProcess>
#include <QSaveFile>
#include <QStorageInfo>
#include <QUrl>
#include <QWindow>
#include <sys/stat.h>
#include <unistd.h>

void MacPaths::hideTitleBar(QWindow *window) {
    if (!window) return;
    NSView *view = (__bridge NSView *)(void *)window->winId();
    NSWindow *native = view.window;
    native.titleVisibility = NSWindowTitleHidden;
    native.titlebarAppearsTransparent = YES;
    for (NSNumber *kind in @[@(NSWindowCloseButton), @(NSWindowMiniaturizeButton), @(NSWindowZoomButton)])
        [native standardWindowButton:(NSWindowButton)kind.integerValue].hidden = YES;
}

void MacPaths::setNativeAppearance(bool light) {
    NSApp.appearance = [NSAppearance appearanceNamed:light ? NSAppearanceNameAqua : NSAppearanceNameDarkAqua];
}

static NSURL *fileURL(const QString &path) {
    return [NSURL fileURLWithPath:path.toNSString()];
}
static QString appName(NSURL *url) {
    if (!url) return {};
    NSString *name = [NSFileManager.defaultManager displayNameAtPath:url.path];
    return QString::fromNSString([name stringByDeletingPathExtension]);
}
QString FileOps::defaultAppName(const QString &mime) {
    UTType *type = [UTType typeWithMIMEType:mime.toNSString()];
    return type ? appName([NSWorkspace.sharedWorkspace URLForApplicationToOpenContentType:type]) : QString();
}
QString FileOps::defaultAppFor(const QString &path) {
    return QString::fromNSString([NSWorkspace.sharedWorkspace URLForApplicationToOpenURL:fileURL(path)].path);
}
QString FileOps::openInDefaultApp(const QString &path) {
    if (const auto problem = linkProblem(path); !problem.isEmpty()) return problem;
    if (![NSWorkspace.sharedWorkspace openURL:fileURL(path)]) return tr("Couldn't open %1.").arg(path);
    FolderModel::recordRecentAsync(path);
    return {};
}
QVariantList FileOps::appsFor(const QString &path, const QString &mime) const {
    NSWorkspace *ws = NSWorkspace.sharedWorkspace;
    NSArray<NSURL *> *urls = nil;
    QString first;
    if (!path.isEmpty()) {
        urls = [ws URLsForApplicationsToOpenURL:fileURL(path)];
        first = defaultAppFor(path);
    } else if (UTType *type = [UTType typeWithMIMEType:mime.toNSString()]) {
        urls = [ws URLsForApplicationsToOpenContentType:type];
        first = QString::fromNSString([ws URLForApplicationToOpenContentType:type].path);
    }
    QVariantList apps;
    for (NSURL *url in urls) {
        const QString id = QString::fromNSString(url.path);
        QVariantMap item{{"id",id},{"name",appName(url)},{"isDefault",id == first}};
        if (id == first) apps.prepend(item); else apps.append(item);
    }
    return apps;
}
QVariantList FileOps::allApps(const QString &path, const QString &mime) const {
    QVariantList apps = appsFor(path, mime);
    QSet<QString> seen;
    for (const QVariant &app : apps) seen.insert(app.toMap().value("id").toString());
    for (const QString &dir : {QStringLiteral("/Applications"), QStringLiteral("/System/Applications"), QDir::homePath() + "/Applications"}) {
        for (const QFileInfo &bundle : QDir(dir).entryInfoList({"*.app"}, QDir::Dirs)) {
            const QString id = bundle.absoluteFilePath();
            if (!seen.contains(id)) apps.append(QVariantMap{{"id",id},{"name",appName(fileURL(id))}});
            seen.insert(id);
        }
    }
    return apps;
}
void FileOps::openWith(const QString &path, const QString &id) {
    if (const auto problem = linkProblem(path); !problem.isEmpty()) { emit failed(problem); return; }
    QPointer<FileOps> self(this);
    [NSWorkspace.sharedWorkspace openURLs:@[fileURL(path)] withApplicationAtURL:fileURL(id)
        configuration:NSWorkspaceOpenConfiguration.configuration completionHandler:^(NSRunningApplication *, NSError *error) {
            if (error && self) emit self->failed(QString::fromNSString(error.localizedDescription));
            else if (!error) FolderModel::recordRecentAsync(path);
        }];
}
void FileOps::setDefaultApp(const QString &path, const QString &id) {
    QPointer<FileOps> self(this);
    [NSWorkspace.sharedWorkspace setDefaultApplicationAtURL:fileURL(id) toOpenContentTypeOfFileAtURL:fileURL(path)
        completionHandler:^(NSError *error) {
            if (error && self) emit self->failed(QString::fromNSString(error.localizedDescription));
        }];
}
void FileOps::openTerminal(const QString &folder) {
    QString terminal = MacPaths::managedRoot() + "/desktop/terminal";
    if (!MacPaths::managedRoot().isEmpty() && QProcess::startDetached(terminal, {}, folder)) return;
    if (!QProcess::startDetached("/usr/bin/open", {"-a","Terminal",folder}))
        emit failed(tr("Couldn't open Terminal."));
}

QString FileOps::homeTrash() { return QDir::homePath() + "/.Trash"; }
QStringList FileOps::trashDirs() {
    QStringList result{homeTrash()};
    for (const auto &volume : QStorageInfo::mountedVolumes()) {
        if (!volume.rootPath().startsWith("/Volumes/")) continue;
        QString dir = volume.rootPath() + "/.Trashes/" + QString::number(getuid());
        if (QFileInfo(dir).isDir()) result << dir;
    }
    return result;
}
bool FileOps::inTrash(const QString &path) {
    const QString clean = QDir::cleanPath(path);
    if (clean == homeTrash() || clean.startsWith(homeTrash() + '/')) return true;
    if (clean.startsWith("/Volumes/"))
        for (const QString &dir : trashDirs()) if (clean == dir || clean.startsWith(dir + '/')) return true;
    return false;
}
QString FileOps::infoFileFor(const QString &path) {
    struct stat st{};
    if (!inTrash(path) || ::lstat(QFile::encodeName(path).constData(), &st) != 0) return {};
    const auto key = QCryptographicHash::hash(QFile::encodeName(path) + ':' + QByteArray::number(st.st_dev)
        + ':' + QByteArray::number(qulonglong(st.st_ino)), QCryptographicHash::Sha256).toHex();
    return MacPaths::data() + "/trash-info/" + QString::fromLatin1(key);
}
QString FileOps::trashOne(const QString &path, QString *error) {
    NSURL *result = nil;
    NSError *problem = nil;
    if (![NSFileManager.defaultManager trashItemAtURL:fileURL(path) resultingItemURL:&result error:&problem]) {
        *error = QString::fromNSString(problem.localizedDescription);
        return {};
    }
    const QString trashed = QString::fromNSString(result.path);
    const QString notePath = infoFileFor(trashed);
    if (!notePath.isEmpty() && QDir().mkpath(QFileInfo(notePath).absolutePath())) {
        QSaveFile note(notePath);
        if (note.open(QIODevice::WriteOnly)) {
            note.write("[Trash Info]\nPath=" + QUrl::toPercentEncoding(QFileInfo(path).absoluteFilePath(), "/")
                + "\nDeletionDate=" + QDateTime::currentDateTime().toString(Qt::ISODate).toUtf8() + "\n");
            note.commit();
        }
    }
    return trashed;
}

// macOS presents its own credentials dialog for network shares. Mounted shares
// also appear in the same /Volumes list as local external disks.
Mounter::Mounter(QObject *parent) : QObject(parent) {}
Mounter::~Mounter() = default;
QString Mounter::root() { return QStringLiteral("/Volumes"); }
QHash<QString,QString> &Mounter::known() { static QHash<QString,QString> mounts; return mounts; }
QString Mounter::folderFor(const QString &uri) { return known().value(uri); }
QString Mounter::destinationFor(const QString &uri) { return folderFor(uri); }
void Mounter::mount(const QString &uri, bool) {
    const QUrl url(uri);
    if (url.scheme() != "smb" && url.scheme() != "afp") {
        emit failed(tr("Use a mounted volume or connect with an smb:// address on macOS."));
        return;
    }
    if (!QDesktopServices::openUrl(url)) emit failed(tr("Couldn't open this network share."));
}
void Mounter::providePassword(const QString &, const QString &, const QString &, bool) {}
void Mounter::connectAsGuest() {}
void Mounter::choose(int) {}
void Mounter::cancel() {}
