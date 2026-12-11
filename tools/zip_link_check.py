#!/usr/bin/env python3
"""Every relative link and image in a markdown page of a release zip must resolve to a file or folder inside the zip.

  zip_link_check.py ZIP     exit 0 when every one resolves, exit 1 and the first twelve that do not otherwise
"""
import posixpath
import re
import sys
import zipfile

LINK = re.compile(r'!?\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)')


def broken_links(archive: zipfile.ZipFile) -> list[str]:
    names = set(archive.namelist())
    bad = []
    for name in sorted(names):
        if not name.endswith(".md"):
            continue
        text = re.sub(r"```.*?```", "", archive.read(name).decode("utf-8"), flags=re.S)
        for target in LINK.findall(text):
            if re.match(r"^([a-z][a-z0-9+.-]*:|#)", target):
                continue
            path = posixpath.normpath(posixpath.join(posixpath.dirname(name), target.split("#", 1)[0]))
            if path not in names and not any(n.startswith(path + "/") for n in names):
                bad.append("%s -> %s" % (name, target))
    return bad


if __name__ == "__main__":
    problems = broken_links(zipfile.ZipFile(sys.argv[1]))
    if problems:
        print("\n".join(problems[:12]), file=sys.stderr)
        sys.exit(1)
