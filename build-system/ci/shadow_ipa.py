"""Publish one re-signable IPA. Keep the plug-in path understood by 2.9.0."""
from pathlib import Path
from zipfile import ZipFile
import copy
import plistlib
import shutil
import sys

APP = "Payload/Telegram.app/"
PLUGINS = APP + "PlugIns/"
SERVICE = PLUGINS + "NotificationService.appex/"


def validate(archive, build):
    names = archive.namelist()
    if len(set(names)) != len(names):
        raise ValueError("Duplicate IPA entry")
    folders = {name[len(PLUGINS):].split("/")[0] for name in names
               if name.startswith(PLUGINS) and name != PLUGINS}
    if len(folders) != 1 or not next(iter(folders)).endswith(".appex"):
        raise ValueError("Expected exactly one extension")
    folder = PLUGINS + next(iter(folders)) + "/"

    def info(path):
        plist = plistlib.loads(archive.read(path + "Info.plist"))
        if str(plist["CFBundleVersion"]) != str(build):
            raise ValueError("Unexpected CFBundleVersion")
        executable = plist["CFBundleExecutable"]
        if "/" in executable or not executable or not archive.getinfo(path + executable).file_size:
            raise ValueError("Missing executable")
        return plist

    app, extension = info(APP), info(folder)
    if (extension["CFBundleIdentifier"] != app["CFBundleIdentifier"] + ".NotificationService"
            or extension["NSExtension"]["NSExtensionPointIdentifier"] != "com.apple.usernotifications.service"):
        raise ValueError("Unexpected notification service identity")
    return folder


def prepare(source, output, build):
    with ZipFile(source) as original:
        folder = validate(original, build)
        with ZipFile(output, "x") as result:
            for item in original.infolist():
                entry = copy.copy(item)
                if entry.filename.startswith(folder):
                    entry.filename = SERVICE + entry.filename[len(folder):]
                with original.open(item) as src, result.open(entry, "w") as dest:
                    shutil.copyfileobj(src, dest, 1024 * 1024)
    with ZipFile(output) as result:
        if validate(result, build) != SERVICE or result.testzip() is not None:
            raise ValueError("Invalid output IPA")


if __name__ == "__main__":
    prepare(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3])
