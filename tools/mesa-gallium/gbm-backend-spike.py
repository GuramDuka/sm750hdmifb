#!/usr/bin/env python3
"""Rootless proof for the kernel-name-selected private gbm backend.

Builds selector-05-gbm twice with mesa/build.sh, stages it beside copies of the
host gbm backends and host EGL vendor files, then runs the probes inside
`unshare -r -m` with bind mounts over /usr/lib64/gbm and
/usr/share/glvnd/egl_vendor.d and `env -i`. No environment variable selects a
driver, nothing is installed, and the host files are hashed before and after.

Output: the transcript is both printed and written to --out (default
docs/evidence/mesa-gallium/17-gbm-backend-spike.txt).
"""

import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
DEFAULT_WORKDIR = Path("/mega/tmp/sm750/mesa-gallium")
PROBE = REPO / "tools/mesa-gallium/probe"
HOST_GBM = Path("/usr/lib64/gbm")
HOST_VENDORS = Path("/usr/share/glvnd/egl_vendor.d")
HOST_FILES = [
    Path("/usr/lib64/libgbm.so.1"),
    Path("/usr/lib64/gbm/dri_gbm.so"),
    Path("/usr/share/glvnd/egl_vendor.d/50_mesa.json"),
]
RECORDED_SELECTOR05 = {
    "lib/libEGL_sm750hdmifb.so.0":
        "ada76664f48f1f121266a6b73ba0077227e66a6ac0b3add000a8e1a07025c29c",
    # Reference after the T7 RUNPATH fix: pre-fix ed0a5140 carried
    # /mega/tmp/sm750/mesa-gallium/pkgshim in RUNPATH (an injection point in a
    # 0777 non-sticky dir), so the reference moved with that fix.
    "lib/libgallium-sm750hdmifb-25.3.6.so":
        "769eb87bd0f3fe3efd0b1d26253cb820be6b0c5f1654f12bbaf2c22f92606ec9",
    "05_sm750hdmifb-mesa.json":
        "f5b928107ca4a1c76bc5d718a521f0ec5384d6abba4c3e9eba7efe3c39444797",
}
EXPECTED_INSTALL = {
    "lib/sm750hdmidrm_gbm.so": "/usr/lib64/gbm/sm750hdmidrm_gbm.so",
    "lib/libgallium-sm750hdmifb-25.3.6.so":
        "/usr/lib64/gbm/libgallium-sm750hdmifb-25.3.6.so",
    "lib/libEGL_sm750hdmifb.so.0":
        "/usr/lib64/gbm/libEGL_sm750hdmifb.so.0",
    "05_sm750hdmifb-mesa.json":
        "/usr/share/glvnd/egl_vendor.d/05_sm750hdmifb-mesa.json",
}
CRASH_MARKERS = ("dri_private", "rip=0x0", "SIGSEGV", "Program received signal")

lines = []
results = []


def say(text=""):
    lines.append(text)


def check(label, ok, detail=""):
    results.append((label, ok, detail))
    # rstrip: the repo whitespace gate rejects trailing blanks in evidence
    say(("CHECK %-52s %s %s" % (label, "PASS" if ok else "FAIL", detail)).rstrip())


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def read_text(path):
    return Path(path).read_text(encoding="utf-8", errors="replace")


def run(cmd, cwd=None):
    env = dict(os.environ)
    env["LC_ALL"] = "C"
    return subprocess.run([str(c) for c in cmd], cwd=str(cwd) if cwd else None,
                          capture_output=True, text=True, errors="replace",
                          env=env)


def parse_keyvals(text):
    out = {}
    for line in text.splitlines():
        if ": " in line and not line.startswith(" "):
            key, value = line.split(": ", 1)
            if re.fullmatch(r"[A-Za-z0-9_]+", key):
                out[key] = value.strip()
    return out


def dir_listing(path):
    rows = []
    for entry in sorted(os.listdir(path)):
        full = path / entry
        if full.is_symlink():
            rows.append("%s -> %s" % (entry, os.readlink(full)))
        else:
            rows.append("%s %d %s" % (entry, full.stat().st_size, sha256(full)))
    return rows


def copy_host_gbm(dest):
    dest.mkdir(parents=True, exist_ok=True)
    copied = []
    for entry in sorted(os.listdir(HOST_GBM)):
        src = HOST_GBM / entry
        dst = dest / entry
        if src.is_symlink():
            os.symlink(os.path.realpath(src), dst)
        else:
            shutil.copyfile(src, dst)
        copied.append(entry)
    return copied


def stage(work, sel_gbm, with_private_backend):
    root = work / ("stage" if with_private_backend else "stage-nobackend")
    if root.exists():
        shutil.rmtree(root)
    gbm_dir = root / "gbm"
    vendor_dir = root / "vendor"
    copy_host_gbm(gbm_dir)
    vendor_dir.mkdir(parents=True)
    host_vendors = [p for p in sorted(HOST_VENDORS.glob("*.json"))
                    if not p.name.startswith("05_sm750hdmifb")]
    for src in host_vendors:
        shutil.copyfile(src, vendor_dir / src.name)
    shutil.copyfile(sel_gbm / "05_sm750hdmifb-mesa.json",
                    vendor_dir / "05_sm750hdmifb-mesa.json")
    if with_private_backend:
        for entry in sorted((sel_gbm / "lib").iterdir()):
            shutil.copyfile(entry, gbm_dir / entry.name)
    return root


def ns_run(stage_root, probe, args):
    inner = (
        "mount --bind {g} /usr/lib64/gbm && "
        "mount --bind {v} /usr/share/glvnd/egl_vendor.d && "
        "exec env -i PATH=/usr/bin:/bin HOME=/mega/tmp/sm750 LC_ALL=C "
        "python3 -u {p} {a}"
    ).format(g=stage_root / "gbm", v=stage_root / "vendor",
             p=probe, a=" ".join(args))
    return run(["unshare", "-r", "-m", "/bin/sh", "-c", inner])


def say_cmd(stage_root, probe, args):
    say("CMD: unshare -r -m sh -c 'mount --bind %s /usr/lib64/gbm && "
        "mount --bind %s /usr/share/glvnd/egl_vendor.d && env -i "
        "PATH=/usr/bin:/bin HOME=/mega/tmp/sm750 LC_ALL=C python3 -u %s %s'"
        % (stage_root / "gbm", stage_root / "vendor",
           probe.relative_to(REPO), " ".join(args)))


def readelf_dynamic(path):
    p = run(["readelf", "-d", path])
    return p.stdout


def runpaths(text):
    return re.findall(r"Library runpath: \[(.*)\]", text)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workdir", default=str(DEFAULT_WORKDIR))
    ap.add_argument("--out", default=str(REPO / "docs/evidence/mesa-gallium/"
                                         "17-gbm-backend-spike.txt"))
    ap.add_argument("--skip-build", action="store_true")
    args = ap.parse_args()

    workdir = Path(args.workdir)
    work = workdir / "spike-gbm"
    sel05 = workdir / "selector-05"
    sel_gbm = workdir / "selector-05-gbm"
    say("SPIKE: private kernel-name-selected gbm backend for sm750hdmidrm")
    say("HOST: Mesa 25.3.6 from the Fedora 43 source, stock /usr/lib64/libgbm.so.1")
    say("REPO: " + str(REPO))
    say("WORK: " + str(work))
    say("NO ENV SELECTOR: env -i carries only PATH, HOME and LC_ALL")

    if work.exists():
        shutil.rmtree(work)
    work.mkdir(parents=True)

    # Byte identity of the Fedora files, before any arm.
    before_sha = {str(p): sha256(p) for p in HOST_FILES}
    before_gbm = dir_listing(HOST_GBM)
    before_vendors = dir_listing(HOST_VENDORS)

    # Two cold builds. build.sh removes $SRC and $BUILD first.
    build_rc = []
    build_sha = {}
    for index in () if args.skip_build else (1, 2):
        log = work / ("build%d.log" % index)
        say("")
        say("== BUILD %d ==" % index)
        say("CMD: bash mesa/build.sh   (log %s)" % log)
        started = time.time()
        with open(log, "wb") as handle:
            proc = subprocess.run(["bash", str(REPO / "mesa/build.sh")],
                                  cwd=str(REPO), stdout=handle,
                                  stderr=subprocess.STDOUT,
                                  env={**os.environ, "LC_ALL": "C"})
        elapsed = int(time.time() - started)
        build_rc.append(proc.returncode)
        say("BUILD %d: rc=%d elapsed=%ds" % (index, proc.returncode, elapsed))
        for line in read_text(log).splitlines():
            if line.startswith("build.sh:"):
                say("  " + line)
        if proc.returncode != 0:
            say("BUILD %d TAIL:" % index)
            for line in read_text(log).splitlines()[-20:]:
                say("  " + line)
            build_sha[index] = None
            continue
        snapshot = {}
        for selector in (sel05, sel_gbm):
            sums = selector / "SHA256SUMS"
            if not sums.is_file():
                snapshot[str(selector)] = None
                continue
            shutil.copyfile(sums, work / ("build%d-%s.sha256sums"
                                          % (index, selector.name)))
            snapshot[str(selector)] = read_text(sums)
            say("BUILD %d %s:" % (index, selector.name))
            for line in read_text(sums).splitlines():
                say("  " + line)
        build_sha[index] = snapshot

    if not args.skip_build and (not all(rc == 0 for rc in build_rc) or
                               build_sha.get(1) is None):
        say("")
        say("RESULT: FAIL one of the two builds did not complete")
        say("VERDICT: NO-GO")
        write_out(args.out)
        return 1

    say("")
    say("== DETERMINISM ==")
    if args.skip_build:
        say("SKIPPED: --skip-build")
    for selector in (() if args.skip_build else (sel05, sel_gbm)):
        key = str(selector)
        same = build_sha[1][key] == build_sha[2][key]
        check("two builds identical: " + selector.name, same)
        if not same:
            say("  build1: " + str(build_sha[1][key]))
            say("  build2: " + str(build_sha[2][key]))
    recorded_ok = True
    for name, expected in sorted(RECORDED_SELECTOR05.items()):
        entry = [line for line in read_text(sel05 / "SHA256SUMS").splitlines()
                 if line.endswith(" " + name)]
        got = entry[0].split(" ")[0] if entry else ""
        recorded_ok = recorded_ok and got == expected
        if got != expected:
            say("  selector-05 %s: got %s expected %s" % (name, got, expected))
    check("selector-05 sha256 matches the recorded reference",
          recorded_ok)

    # Staging.
    say("")
    say("== STAGE ==")
    stage_ok = stage(work, sel_gbm, True)
    stage_neg = stage(work, sel_gbm, False)
    for root in (stage_ok, stage_neg):
        say("STAGE %s: %s" % (root.name,
                             " ".join(sorted(os.listdir(root / "gbm")))))
        say("STAGE %s vendor: %s"
            % (root.name, " ".join(sorted(os.listdir(root / "vendor")))))

    # Structure of the produced selector.
    say("")
    say("== STRUCTURE ==")
    manifest = sel_gbm / "MANIFEST"
    manifest_rows = {}
    if manifest.is_file():
        for line in read_text(manifest).splitlines():
            if line.strip():
                rel, install = line.split()
                manifest_rows[rel] = install
    check("MANIFEST lists the four produced files",
          sorted(manifest_rows.items()) == sorted(EXPECTED_INSTALL.items()),
          str(len(manifest_rows)) + " entries")
    sums = {}
    if (sel_gbm / "SHA256SUMS").is_file():
        for line in read_text(sel_gbm / "SHA256SUMS").splitlines():
            digest, rel = line.split()
            sums[rel] = digest
    check("SHA256SUMS covers lib/* and the vendor json",
          sorted(sums) == sorted(EXPECTED_INSTALL.keys()), str(len(sums)))
    staged_ok = all((sel_gbm / rel).is_file() and
                    sha256(sel_gbm / rel) == sums.get(rel) for rel in sums)
    check("staged bytes match SHA256SUMS", staged_ok)
    gallium_images = sorted((sel_gbm / "lib").glob("libgallium*"))
    check("exactly one private libgallium image in the stage",
          len(gallium_images) == 1,
          " ".join(p.name for p in gallium_images))
    json_text = read_text(sel_gbm / "05_sm750hdmifb-mesa.json")
    check("vendor json library_path is the install path",
          '"/usr/lib64/gbm/libEGL_sm750hdmifb.so.0"' in json_text)
    backend_dyn = readelf_dynamic(sel_gbm / "lib/sm750hdmidrm_gbm.so")
    egl_dyn = readelf_dynamic(sel_gbm / "lib/libEGL_sm750hdmifb.so.0")
    gallium_name = "libgallium-sm750hdmifb-25.3.6.so"
    check("backend SONAME is sm750hdmidrm_gbm.so",
          "Library soname: [sm750hdmidrm_gbm.so]" in backend_dyn)
    check("backend NEEDED is the private libgallium",
          gallium_name in backend_dyn)
    check("backend RUNPATH is $ORIGIN",
          "$ORIGIN" in backend_dyn and "Library runpath" in backend_dyn)
    check("private EGL SONAME and NEEDED private libgallium",
          "Library soname: [libEGL_sm750hdmifb.so.0]" in egl_dyn and
          gallium_name in egl_dyn)
    check("private EGL RUNPATH is $ORIGIN", "$ORIGIN" in egl_dyn)
    gallium_dyn = readelf_dynamic(sel_gbm / "lib" / gallium_name)
    backend_rp = runpaths(backend_dyn)
    egl_rp = runpaths(egl_dyn)
    gallium_rp = runpaths(gallium_dyn)
    say("RUNPATH before T7 fix: %s [/mega/tmp/sm750/mesa-gallium/pkgshim]"
        " (defect)" % gallium_name)
    say("RUNPATH after  T7 fix: %s [%s]"
        % (gallium_name, gallium_rp[0] if gallium_rp else "none"))
    say("RUNPATH after  T7 fix: libEGL_sm750hdmifb.so.0 [%s]"
        % (egl_rp[0] if egl_rp else "none"))
    say("RUNPATH after  T7 fix: sm750hdmidrm_gbm.so [%s]"
        % (backend_rp[0] if backend_rp else "none"))
    check("private libgallium RUNPATH is $ORIGIN only",
          gallium_rp == ["$ORIGIN"], str(gallium_rp))
    check("every selector RUNPATH is $ORIGIN only",
          all(rp == "$ORIGIN"
              for rp in backend_rp + egl_rp + gallium_rp))
    check("private backend differs from the stock dri_gbm.so",
          sha256(sel_gbm / "lib/sm750hdmidrm_gbm.so") !=
          sha256(HOST_GBM / "dri_gbm.so"))
    check("backend exports gbmint_get_backend",
          "gbmint_get_backend" in run(["nm", "-D", "--defined-only",
                                       sel_gbm / "lib/sm750hdmidrm_gbm.so"]).stdout)

    # Arms. Each probe runs in its own user namespace and process.
    say("")
    say("== ARM 1: card0 through the private gbm backend ==")
    say_cmd(stage_ok, PROBE / "gbm-display.py",
            ["--card", "/dev/dri/card0", "--expect-backend", "drm",
             "--expect-driver", "sm750hdmidrm"])
    arm1 = ns_run(stage_ok, PROBE / "gbm-display.py",
                  ["--card", "/dev/dri/card0", "--expect-backend", "drm",
                   "--expect-driver", "sm750hdmidrm"])
    say(arm1.stdout.rstrip())
    if arm1.stderr.strip():
        say("STDERR:")
        say(arm1.stderr.rstrip())
    kv1 = parse_keyvals(arm1.stdout)
    banner1 = arm1.stderr.count("sm750hdmidrm: SM750 screen created")
    check("card0 gbm backend object is the private file",
          kv1.get("GBM_BACKEND_OBJECTS") ==
          "/usr/lib64/gbm/sm750hdmidrm_gbm.so",
          kv1.get("GBM_BACKEND_OBJECTS", ""))
    check("card0 display created with EGL_MESA_query_driver sm750hdmidrm",
          kv1.get("DISPLAY") == "created" and
          kv1.get("EGL_MESA_query_driver") == "sm750hdmidrm")
    check("card0 config, context and GL error 0",
          arm1.returncode == 0 and kv1.get("GL_ERROR") == "0" and
          kv1.get("EGL_CONTEXT", "0x0") != "0x0" and
          kv1.get("GL_RENDERER", "").startswith("llvmpipe"))
    check("card0 SM750 screen line appears exactly once", banner1 == 1,
          "count=%d" % banner1)

    say("")
    say("== ARM 2: one SM750 banner per process (second process) ==")
    say_cmd(stage_ok, PROBE / "gbm-display.py",
            ["--card", "/dev/dri/card0", "--expect-driver", "sm750hdmidrm"])
    arm2 = ns_run(stage_ok, PROBE / "gbm-display.py",
                  ["--card", "/dev/dri/card0", "--expect-driver",
                   "sm750hdmidrm"])
    say(arm2.stdout.rstrip())
    banner2 = arm2.stderr.count("sm750hdmidrm: SM750 screen created")
    check("second process also prints exactly one SM750 line", banner2 == 1,
          "count=%d" % banner2)

    # Decline arm: every NVIDIA card of the host.
    say("")
    say("== ARM 3: decline arm, NVIDIA cards ==")
    decline_cards = []
    for card in sorted(Path("/dev/dri").glob("card*")):
        sysdir = Path("/sys/class/drm") / card.name / "device"
        try:
            vendor = int((sysdir / "vendor").read_text().strip(), 16)
            device = int((sysdir / "device").read_text().strip(), 16)
        except (OSError, ValueError):
            continue
        if vendor == 0x10DE:
            decline_cards.append((card, vendor, device))
    if not decline_cards:
        check("decline arm found NVIDIA cards", False, "none")
    for card, vendor, device in decline_cards:
        say("")
        say("CARD %s %04x:%04x" % (card, vendor, device))
        say_cmd(stage_ok, PROBE / "gbm-display.py", ["--card", str(card)])
        arm = ns_run(stage_ok, PROBE / "gbm-display.py", ["--card", str(card)])
        say(arm.stdout.rstrip())
        if arm.stderr.strip():
            say("STDERR:")
            say(arm.stderr.rstrip())
        kv = parse_keyvals(arm.stdout)
        banner = arm.stderr.count("sm750hdmidrm: SM750 screen created")
        stock = (kv.get("GBM_BACKEND") == "nvidia" and
                 kv.get("DISPLAY") == "created" and
                 kv.get("GL_ERROR") == "0" and
                 kv.get("GL_VENDOR", "").startswith("NVIDIA") and
                 "llvmpipe" not in kv.get("GL_RENDERER", "") and
                 kv.get("EGL_DRIVER", "") == "")
        check("decline %s: stock backend and stock driver" % card.name,
              stock and banner == 0,
              "backend=%s renderer=%s banner=%d"
              % (kv.get("GBM_BACKEND"), kv.get("GL_RENDERER"), banner))

    say("")
    say("== ARM 4: negative control, private backend renamed away ==")
    say_cmd(stage_neg, PROBE / "gbm-display.py", ["--card", "/dev/dri/card0"])
    arm4 = ns_run(stage_neg, PROBE / "gbm-display.py",
                  ["--card", "/dev/dri/card0"])
    say(arm4.stdout.rstrip())
    if arm4.stderr.strip():
        say("STDERR:")
        say(arm4.stderr.rstrip())
    kv4 = parse_keyvals(arm4.stdout)
    banner4 = arm4.stderr.count("sm750hdmidrm: SM750 screen created")
    check("without the private backend, selection reverts to kms_swrast",
          kv4.get("GBM_BACKEND") == "drm" and
          kv4.get("EGL_MESA_query_driver") == "kms_swrast" and
          banner4 == 0 and arm4.returncode == 0,
          "driver=%s" % kv4.get("EGL_MESA_query_driver"))

    say("")
    say("== ARM 5: backend create_device refusal, direct ABI call ==")
    refusal_cmd = ["--backend", str(sel_gbm / "lib/sm750hdmidrm_gbm.so"),
                   "--accept", "/dev/dri/card0"]
    for card, _, _ in decline_cards:
        refusal_cmd += ["--refuse", str(card)]
    say("CMD: python3 -u tools/mesa-gallium/probe/gbm-refusal.py " +
        " ".join(refusal_cmd))
    arm5 = run(["python3", "-u", str(PROBE / "gbm-refusal.py")] + refusal_cmd)
    say(arm5.stdout.rstrip())
    if arm5.stderr.strip():
        say("STDERR:")
        say(arm5.stderr.rstrip())
    refusals = arm5.stderr.count(
        "sm750hdmidrm_gbm: refusing a device that is not sm750hdmidrm")
    check("ABI: card0 accepted as drm, every NVIDIA fd refused",
          arm5.returncode == 0 and
          "CARD /dev/dri/card0: CREATE device name=drm" in arm5.stdout and
          refusals == len(decline_cards),
          "refusal lines=%d of %d" % (refusals, len(decline_cards)))

    # Crash class from criterion 7 of the previous arm.
    say("")
    say("== CRASH CLASS ==")
    all_runs = [("arm1", arm1), ("arm2", arm2), ("arm4", arm4), ("arm5", arm5)]
    crashed = [(name, p.returncode) for name, p in all_runs
               if p.returncode < 0]
    markers = [(name, marker) for name, p in all_runs
               for marker in CRASH_MARKERS
               if marker in (p.stdout + p.stderr)]
    if crashed or markers:
        say("CRASH SIGNAL: " + str(crashed) + " markers=" + str(markers))
        for name, p in all_runs:
            if p.returncode < 0 or any(m in p.stdout + p.stderr
                                       for m in CRASH_MARKERS):
                say("-- %s stderr --" % name)
                say(p.stderr.rstrip())
    check("no platform_drm.c dri_private NULL / rip=0x0 crash",
          not crashed and not markers)

    # Host bytes and listings.
    say("")
    say("== HOST UNCHANGED ==")
    after_sha = {str(p): sha256(p) for p in HOST_FILES}
    for path in HOST_FILES:
        ok = before_sha[str(path)] == after_sha[str(path)]
        say("SHA256 %-45s %s %s" % (path, "same" if ok else "CHANGED",
                                    after_sha[str(path)]))
        check("unchanged: " + str(path), ok, after_sha[str(path)])
    after_gbm = dir_listing(HOST_GBM)
    after_vendors = dir_listing(HOST_VENDORS)
    check("/usr/lib64/gbm listing unchanged", before_gbm == after_gbm)
    check("/usr/share/glvnd/egl_vendor.d listing unchanged",
          before_vendors == after_vendors)
    say("HOST GBM: " + " ".join(before_gbm))

    # ASCII-only deliverable tree.
    say("")
    say("== ASCII ==")
    text_files = [sel_gbm / "05_sm750hdmifb-mesa.json", manifest,
                  sel_gbm / "SHA256SUMS",
                  REPO / "mesa/build.sh",
                  REPO / "mesa/patches/0003-sm750-gbm-backend.patch",
                  REPO / "tools/mesa-gallium/gbm-backend-spike.py",
                  PROBE / "gbm-display.py", PROBE / "gbm-refusal.py"]
    bad = []
    for path in text_files:
        data = Path(path).read_bytes()
        if any(byte > 0x7F for byte in data):
            bad.append(str(path))
    check("new text files are ASCII only", not bad, " ".join(bad))

    say("")
    say("== CRITERIA ==")
    for label, ok, detail in results:
        say("%-4s %s %s" % ("GO" if ok else "FAIL", label, detail))
    verdict = all(ok for _, ok, _ in results)
    say("")
    say("RESULT: " + ("PASS" if verdict else "FAIL"))
    say("VERDICT: " + ("GO" if verdict else "NO-GO"))
    write_out(args.out)
    return 0 if verdict else 1


def write_out(path):
    text = "\n".join(lines) + "\n"
    out = Path(path)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(text, encoding="ascii")
    sys.stdout.write(text)


if __name__ == "__main__":
    sys.exit(main())
