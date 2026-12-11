"""Verify that every bundled Mach-O can load on a clean Intel or Apple silicon Mac."""
from pathlib import Path
import subprocess
import sys
app = Path(sys.argv[1]).resolve()
contents = app / "Contents"
for binary in contents.rglob("*"):
    if binary.is_symlink() or not binary.is_file():
        continue
    with binary.open("rb") as file:
        if file.read(4) not in (b"\xca\xfe\xba\xbe", b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbf"):
            continue
    arches = subprocess.check_output(["/usr/bin/lipo", "-archs", binary], text=True).split()
    if not {"arm64", "x86_64"}.issubset(arches):
        sys.exit(f"{binary.name} has incomplete architectures: {arches}")
    for arch in ("arm64", "x86_64"):
        deps = subprocess.check_output(["otool", "-arch", arch, "-L", binary], text=True).splitlines()[1:]
        own_id = subprocess.check_output(["otool", "-arch", arch, "-D", binary], text=True).splitlines()[1:]
        for line in deps:
            dependency = line.strip().split(" (compatibility version")[0]
            if dependency in own_id:
                continue
            if dependency.startswith(("/System/Library/", "/usr/lib/")):
                continue
            resolved = dependency.replace("@loader_path", str(binary.parent)).replace("@executable_path", str(contents / "MacOS"))
            resolved = Path(resolved.replace("@rpath", str(contents / "Frameworks"))).resolve()
            if not resolved.is_relative_to(app) or not resolved.exists():
                sys.exit(f"{binary.name} requires unavailable {dependency} ({arch})")
