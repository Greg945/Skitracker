#!/usr/bin/env python3
"""Publish a file built by GitHub Actions as a release, so the update button in the apps finds it.

Usage (from the repo root):  scripts/ci_release.py ios|android <file> <commit> [--dry-run]

Does nothing if this build is already released. Release notes are the lines of `AppVersion.changes` that the last
release did not have. Tags and file names: docs/features/app-update.md. Needs `gh` with GH_TOKEN.
"""
import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = "Greg945/Skitracker"
BOT = "github-actions[bot]"
PREFIX = re.compile(r"^(?:Wie iOS )?\d+\.\d+(?: und \d+\.\d+| bis \d+\.\d+)?:\s*")

IOS = {
    "source": "ios/Skitracker/App/AppVersion.swift",
    "changes": "static let changes",
    "tag": re.compile(r"ios-(\d+)"),
    "asset": "Skitracker.ipa",
    "latest": "true",
    "footer": "Unsigniertes IPA: mit Sideloadly oder SideStore installieren, ohne die alte App vorher zu löschen. "
              "Vorher in den Einstellungen ein Backup sichern.",
}
ANDROID = {
    "source": "android/app/src/main/kotlin/com/greg/skitracker/app/AppVersion.kt",
    "changes": "val changes = listOf(",
    "tag": re.compile(r"android-(\d+)\.(\d+)"),
    "asset": "Skitracker.apk",
    "latest": "false",
    "footer": "Für Android ab Version 10. Einfach über die vorhandene App installieren und die alte nicht deinstallieren, "
              "sonst sind die Skitage weg.",
}


def gh(*args):
    return subprocess.run(["gh", *args], check=True, stdout=subprocess.PIPE, text=True).stdout


def number_of(name, source):
    return re.search(rf"\b{name} = \"?([\d.]+)", source).group(1)


def changes(source, marker):
    return re.findall(r'^\s*"(.+)",?$', source.split(marker, 1)[1], re.M)


def check_shared_number():
    """Both apps count one number (SYNC.md, "Versionsnummern"): same build = same version, higher build = higher version."""
    ios, android = (Path(app["source"]).read_text() for app in (IOS, ANDROID))
    gradle = Path("android/app/build.gradle.kts").read_text()
    def key(number, build):
        return int(build), tuple(map(int, number.split(".")))
    i = key(number_of("number", ios), number_of("build", ios))
    a = key(number_of("NUMBER", android), number_of("BUILD", android))
    if (i[0] > a[0]) - (i[0] < a[0]) != (i[1] > a[1]) - (i[1] < a[1]):
        sys.exit(f"✗ Version und Build passen nicht zusammen: iPhone {i}, Android {a}. Regeln: SYNC.md, „Versionsnummern“.")
    if number_of("PATCH", android) != "0":
        sys.exit("✗ PATCH muss 0 sein, Android nimmt die nächste gemeinsame Nummer. Regeln: SYNC.md, „Versionsnummern“.")
    if (number_of("versionCode", gradle), number_of("versionName", gradle)) != (str(a[0] * 100), number_of("NUMBER", android)):
        sys.exit("✗ versionCode/versionName in android/app/build.gradle.kts passen nicht zu AppVersion.kt.")


def digest(path):
    return "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    args = [a for a in sys.argv[1:] if a != "--dry-run"]
    dry = "--dry-run" in sys.argv
    platform, built, commit = args[0], Path(args[1]), args[2]
    app = {"ios": IOS, "android": ANDROID}[platform]

    check_shared_number()

    source = Path(app["source"]).read_text()
    if platform == "ios":
        number, key = number_of("number", source), (int(number_of("build", source)),)
        tag, title = f"ios-{key[0]}", f"Skitracker {number} (Build {key[0]})"
    else:
        number, key = number_of("NUMBER", source), (int(number_of("BUILD", source)), int(number_of("PATCH", source)))
        tag, title = f"android-{key[0]}.{key[1]}", f"Skitracker {number} für Android (Build {key[0]})"

    released = {}
    for release in json.loads(gh("api", f"repos/{REPO}/releases?per_page=100")):
        if not (match := app["tag"].fullmatch(release["tag_name"])):
            continue
        if release["draft"]:
            if release["tag_name"] == tag:
                if release["author"]["login"] != BOT:
                    sys.exit(f"✗ Für {tag} liegt ein Entwurf auf GitHub, der nicht von hier stammt. Erst ansehen.")
                if not dry:   # left over from an interrupted run of this script
                    gh("api", "-X", "DELETE", f"repos/{REPO}/releases/{release['id']}")
            continue
        released[tuple(map(int, match.groups()))] = release["tag_name"]
    if key in released:
        print(f"✓ {tag} ist schon veröffentlicht.")
        return
    if released and max(released) > key:
        print(f"::warning::{released[max(released)]} ist neuer als {tag}, nichts veröffentlicht.")
        return

    lines = changes(source, app["changes"])
    known = set()
    if released:
        previous = gh("api", "-H", "Accept: application/vnd.github.raw",
                      f"repos/{REPO}/contents/{app['source']}?ref={released[max(released)]}")
        known = set(changes(previous, app["changes"]))
    notes = [PREFIX.sub("", c) for c in lines if c not in known]
    if not notes:
        sys.exit(f"✗ Keine neuen Zeilen in AppVersion.changes für {tag}.")
    body = "\n".join(f"- {n}" for n in notes)
    body = f"{body}\n\n{app['footer']}" if platform == "ios" else f"{app['footer']}\n\n{body}"
    print(f"▶︎ {tag}: {title}\n{body}")
    if dry:
        return

    with tempfile.TemporaryDirectory() as folder:
        asset = Path(folder) / app["asset"]
        asset.write_bytes(built.read_bytes())
        # Draft first: the app never sees a release without its complete file.
        gh("release", "create", tag, str(asset), "--repo", REPO, "--draft", "--target", commit,
           "--title", title, "--notes", body)
        drafts = [r for r in json.loads(gh("api", f"repos/{REPO}/releases?per_page=100")) if r["draft"] and r["tag_name"] == tag]
        if len(drafts) != 1 or [a["digest"] for a in drafts[0]["assets"]] != [digest(asset)]:
            sys.exit("✗ Der Entwurf auf GitHub passt nicht zur gebauten Datei, nichts veröffentlicht.")
    live = json.loads(gh("api", "-X", "PATCH", f"repos/{REPO}/releases/{drafts[0]['id']}",
                         "-F", "draft=false", "-f", f"make_latest={app['latest']}"))
    print(f"✓ Veröffentlicht: {live['html_url']}")


if __name__ == "__main__":
    main()
