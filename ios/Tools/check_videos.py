#!/usr/bin/env python3
"""Check that every piste video still exists and may be embedded (YouTube oEmbed, no key needed).

Usage: python3 Tools/check_videos.py [resort-id]    exit code 1 if a video needs a replacement
"""
import json
import sys
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

RESORTS = Path(__file__).resolve().parent.parent / "Skitracker/Resources/Resorts"
REASONS = {401: "embedding disabled", 403: "private", 404: "deleted", 400: "deleted or invalid id"}


def check(video_id):
    """None if fine, otherwise the reason."""
    watch = urllib.parse.quote(f"https://www.youtube.com/watch?v={video_id}", safe="")
    try:
        urllib.request.urlopen(f"https://www.youtube.com/oembed?format=json&url={watch}", timeout=15).close()
        return None
    except urllib.error.HTTPError as e:
        return REASONS.get(e.code, f"HTTP {e.code}")
    except OSError as e:
        return f"network: {e}"


def main():
    resort = sys.argv[1] if len(sys.argv) > 1 else "ischgl"
    videos = json.loads((RESORTS / resort / f"{resort}.videos.json").read_text())["videos"]
    ids = sorted({v["video"] for v in videos})
    with ThreadPoolExecutor(3) as pool:  # be gentle, YouTube limits quickly
        result = dict(zip(ids, pool.map(check, ids)))
    bad = [v for v in videos if result[v["video"]]]
    for v in bad:
        print(f"Piste {v['ref']}: {v['video']} – {result[v['video']]}")
    print(f"{len(videos) - len(bad)} of {len(videos)} pistes ok")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
