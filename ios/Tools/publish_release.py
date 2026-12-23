#!/usr/bin/env python3
"""Publish the iOS build on origin/main as GitHub release `ios-<build>`, so the update button in the app finds it.

Usage (from anywhere):  ios/Tools/publish_release.py [--dry-run]

Builds the IPA in a clean copy of origin/main (never from the working folder, which holds local signing changes).
Uses the GitHub login stored for git on this Mac; the token stays in memory and is never printed or written.
"""
import json
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

REPO = "Greg945/Skitracker"
API = f"https://api.github.com/repos/{REPO}"
UPLOADS = f"https://uploads.github.com/repos/{REPO}"
BUNDLE_ID = "com.greg.Skitracker"
ROOT = Path(__file__).resolve().parents[2]
FOOTER = ("Unsigniertes IPA: mit Sideloadly oder SideStore installieren, ohne die alte App vorher zu löschen. "
          "Vorher in den Einstellungen ein Backup sichern.")


def git(*args, cwd=ROOT, **kw):
    return subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True, text=True, **kw).stdout.strip()


def token():
    out = git("credential", "fill", input="protocol=https\nhost=github.com\n\n")
    for line in out.splitlines():
        if line.startswith("password="):
            return line[len("password="):]
    sys.exit("✗ Kein GitHub-Zugang auf diesem Mac gespeichert.")


def call(method, url, auth=None, data=None, content_type="application/json"):
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "release-script"}
    if auth:
        headers["Authorization"] = f"Bearer {auth}"
    if data is not None:
        headers["Content-Type"] = content_type
        if not isinstance(data, bytes):
            data = json.dumps(data).encode()
    request = urllib.request.Request(url, data=data, method=method, headers=headers)
    with urllib.request.urlopen(request, timeout=600) as response:
        body = response.read()
    return json.loads(body) if body else None


def version(commit):
    source = git("show", f"{commit}:ios/Skitracker/App/AppVersion.swift")
    number = re.search(r'number = "([\d.]+)"', source).group(1)
    build = int(re.search(r"build = (\d+)", source).group(1))
    changes = re.findall(r'^\s*"(.+)",?$', source.split("static let changes", 1)[1], re.M)
    notes = [c[len(number) + 2:] for c in changes if c.startswith(f"{number}: ")]
    return number, build, notes


def build_ipa(commit, target):
    # Not on the Desktop: Xcode's shared asset tool (ibtoold) may have been started by a background service that
    # macOS keeps out of the Desktop, and then every build there fails with "Operation not permitted".
    parent = Path.home() / ".skitracker-local/release"
    parent.mkdir(parents=True, exist_ok=True)
    copy = Path(tempfile.mkdtemp(prefix="release-", dir=parent)) / "src"
    try:
        git("worktree", "add", "--detach", str(copy), commit)
        subprocess.run(["nice", "-n", "10", "Tools/build_ipa.sh"], cwd=copy / "ios", check=True)
        target.parent.mkdir(exist_ok=True)
        shutil.copy2(copy / "ios/build/Skitracker.ipa", target)
    finally:
        subprocess.run(["git", "worktree", "remove", "--force", str(copy)], cwd=ROOT, capture_output=True)
        shutil.rmtree(copy.parent, ignore_errors=True)


def check_ipa(path, number, build):
    with zipfile.ZipFile(path) as z:
        info = plistlib.loads(z.read("Payload/Skitracker.app/Info.plist"))
        assert not any(n.endswith("embedded.mobileprovision") for n in z.namelist()), "IPA enthält ein persönliches Profil"
    found = (info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"])
    assert found == (BUNDLE_ID, number, str(build)), f"IPA passt nicht: {found}"


def main():
    dry = "--dry-run" in sys.argv
    git("fetch", "-q", "origin", "main")
    commit = git("rev-parse", "origin/main")
    number, build, notes = version(commit)
    tag = f"ios-{build}"
    auth = token()
    builds = {}
    for r in call("GET", f"{API}/releases?per_page=100", auth):
        if m := re.fullmatch(r"ios-(\d+)", r["tag_name"]):
            builds[int(m.group(1))] = r
    if build in builds:
        if builds[build]["draft"]:
            sys.exit(f"✗ Für {tag} liegt ein unfertiger Entwurf auf GitHub. Erst ansehen und löschen.")
        print(f"✓ {tag} ist schon veröffentlicht.")
        return
    if builds and max(builds) > build:
        sys.exit(f"✗ ios-{max(builds)} ist neuer als main ({build}).")
    if not notes:
        sys.exit(f"✗ Keine Neuerungen mit „{number}: “ in AppVersion.changes.")

    ipa = ROOT / "ios/build/Skitracker.ipa"
    print(f"▶︎ {number} (Build {build}) aus {commit[:7]}")
    build_ipa(commit, ipa)
    check_ipa(ipa, number, build)
    body = "\n".join(f"- {n}" for n in notes) + "\n\n" + FOOTER
    if dry:
        print(body)
        return

    # Draft first: the app never sees a release without its file.
    draft = call("POST", f"{API}/releases", auth, {"tag_name": tag, "target_commitish": commit, "draft": True,
                                                  "name": f"Skitracker {number} (Build {build})", "body": body})
    try:
        call("POST", f"{UPLOADS}/releases/{draft['id']}/assets?name=Skitracker.ipa", auth, ipa.read_bytes(), "application/octet-stream")
        call("PATCH", f"{API}/releases/{draft['id']}", auth, {"draft": False, "make_latest": "true"})
    except Exception:
        call("DELETE", f"{API}/releases/{draft['id']}", auth)   # only the draft created above
        raise

    # What the app sees: public feed, no login.
    for _ in range(12):
        feed = call("GET", f"{API}/releases?per_page=20")
        live = next((r for r in feed if r["tag_name"] == tag), None)
        if live and live["assets"] and live["assets"][0]["size"] == ipa.stat().st_size:
            print(f"✓ Veröffentlicht: {live['html_url']}")
            return
        time.sleep(5)
    sys.exit("✗ Hochgeladen, aber in der öffentlichen Liste noch nicht zu sehen.")


if __name__ == "__main__":
    try:
        main()
    except urllib.error.HTTPError as error:
        sys.exit(f"✗ GitHub antwortet mit {error.code}: {error.reason}")
    except (subprocess.CalledProcessError, AssertionError) as error:
        sys.exit(f"✗ {error}")
