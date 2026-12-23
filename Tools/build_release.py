"""Builds the release zip: what the game needs, the README, the changelog and the licenses.
   python Tools/build_release.py [folder]      (without a folder: the desktop)
The zip is for others. The addon folder is the source and must not be replaced with it."""
import os, re, sys, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NAME = os.path.basename(ROOT)
SKIP_DIRS = {"Tools", "docs", ".git", "__pycache__"}
SKIP_FILES = {"PLAN.md", ".gitignore", ".gitattributes"}

toc = open(os.path.join(ROOT, NAME + ".toc"), encoding="utf-8").read()
version = re.search(r"^## Version: (\S+)", toc, re.M).group(1)
out_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.expanduser("~"), "Desktop")
out = os.path.join(out_dir, "%s-%s.zip" % (NAME, version))

files = []
for base, dirs, names in os.walk(ROOT):
    dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS)
    for n in sorted(names):
        rel = os.path.relpath(os.path.join(base, n), ROOT)
        if rel not in SKIP_FILES and not n.endswith((".zip", ".bak")):
            files.append(rel)

# every file the toc loads must be there
missing = [l.strip() for l in toc.splitlines()
           if l.strip() and not l.startswith("#") and l.strip().replace("\\", os.sep) not in files]
if missing:
    sys.exit("TOC lists files that are not in the folder: %s" % ", ".join(missing))

with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for rel in files:
        z.write(os.path.join(ROOT, rel), NAME + "/" + rel.replace(os.sep, "/"))
print("%s  (%d files, %d kB)" % (out, len(files), os.path.getsize(out) // 1024))
