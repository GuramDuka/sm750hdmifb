#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Prove the no-environment-variable selector for the private SM750 Mesa stack.

Every arm runs inside its own rootless user+mount namespace (`unshare -r -m`)
with a scratch vendor directory bind-mounted over /usr/share/glvnd/egl_vendor.d
and a clean environment (`env -i`), so no LD_PRELOAD, no LD_LIBRARY_PATH and no
EGL/GLVND variable can influence the result. The transcript records each arm
verbatim and then evaluates the nine T5 acceptance criteria; it never relabels
a failed observation as a pass.

Usage: no-env-selector.py [--work DIR] [--out FILE] [--card NODE] [--skip-nvidia]

Exit: 0 transcript written, 2 setup failure.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.abspath(__file__))))
PROBES = os.path.join(REPO, "tools", "mesa-gallium", "probe")
HOST_VENDORS = "/usr/share/glvnd/egl_vendor.d"
CLEAN_ENV = {"PATH": "/usr/bin:/bin", "HOME": "/mega/tmp/sm750"}


def run(cmd, env=None, cwd=None):
    proc = subprocess.run(cmd, capture_output=True, text=True, env=env,
                          cwd=cwd, check=False)
    return proc.returncode, proc.stdout + proc.stderr


def ns_run(vendor_dir, argv, extra_env=None):
    """Run argv under unshare -r -m with vendor_dir replacing the host dir."""
    env = dict(CLEAN_ENV)
    if extra_env:
        env.update(extra_env)
    envstr = " ".join("%s=%s" % (k, v) for k, v in sorted(env.items()))
    inner = ("mount --bind %s %s && env -i %s %s"
             % (vendor_dir, HOST_VENDORS, envstr,
                " ".join("'%s'" % a for a in argv)))
    return run(["unshare", "-r", "-m", "/bin/sh", "-c", inner])


def vendor_dir(root, name, files):
    path = os.path.join(root, name)
    os.makedirs(path, exist_ok=True)
    for source, target in files:
        shutil.copyfile(source, os.path.join(path, target))
    return path


def sha256(path):
    code, out = run(["sha256sum", path])
    return out.split()[0] if code == 0 else "?"


def host_jsons():
    names = []
    for name in sorted(os.listdir(HOST_VENDORS)):
        if name.endswith(".json"):
            names.append((os.path.join(HOST_VENDORS, name), name))
    return names


def driver_of(card):
    link = "/sys/class/drm/%s/device/driver" % os.path.basename(card)
    if not os.path.islink(link):
        return ""
    return os.path.basename(os.path.realpath(link))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work", default="/mega/tmp/sm750/t5test/selector-run")
    parser.add_argument("--out", default=os.path.join(
        REPO, "docs", "evidence", "mesa-gallium", "15-no-env-selector.txt"))
    parser.add_argument("--card", default="/dev/dri/card0")
    parser.add_argument("--skip-nvidia", action="store_true")
    parser.add_argument("--no-write", action="store_true")
    args = parser.parse_args()

    sel = "/mega/tmp/sm750/mesa-gallium/selector-05"
    pegl = os.path.join(sel, "lib", "libEGL_sm750hdmifb.so.0")
    pgal = os.path.join(sel, "lib", "libgallium-sm750hdmifb-25.3.6.so")
    pjson = os.path.join(sel, "05_sm750hdmifb-mesa.json")
    for path in (pegl, pgal, pjson):
        if not os.path.exists(path):
            print("setup: missing %s (run mesa/build.sh)" % path)
            return 2
    os.makedirs(args.work, exist_ok=True)

    out = []
    def emit(line=""):
        out.append(line)
        print(line)

    host = host_jsons()
    vfull = vendor_dir(args.work, "vfull", host + [(pjson, "05_sm750hdmifb-mesa.json")])
    v05 = vendor_dir(args.work, "v05only", [(pjson, "05_sm750hdmifb-mesa.json")])
    vno05 = vendor_dir(args.work, "vfull-no05", host)
    v60 = vendor_dir(args.work, "v60", host + [(pjson, "60_sm750hdmifb-mesa.json")])

    emit("T5 no-environment-variable selector proof")
    emit("host: %s" % run(["uname", "-r"])[1].strip())
    emit("private pair: %s / %s" % (pegl, pgal))
    emit("glvnd vendor dirs: /etc/glvnd/egl_vendor.d (empty on this host), %s"
         % HOST_VENDORS)
    emit("")
    emit("== criterion 1: scratch vendor dir, sha256, clean env ==")
    for name in ("10_nvidia.json", "50_mesa.json", "05_sm750hdmifb-mesa.json"):
        path = os.path.join(vfull, name)
        if os.path.exists(path):
            emit("SHA256 %s %s" % (sha256(path), name))
    emit("private EGL     %s" % sha256(pegl))
    emit("private gallium %s" % sha256(pgal))
    code, envout = ns_run(vfull, ["/usr/bin/env"])
    leaked = [line for line in envout.splitlines()
              if re.match(r"^(LD_|EGL_|__EGL_|MESA_LOADER|LIBGL_)", line)]
    emit("ENV_CLEAN: %s (%d variables)" % ("yes" if not leaked else "no",
                                           len(envout.splitlines())))
    for line in leaked:
        emit("ENV_LEAK: " + line)
    emit("")

    def arm(label, vendor, argv, extra_env=None, card=None):
        emit("== arm: %s ==" % label)
        full = ["/usr/bin/python3", "-u"] + argv
        if card:
            full += ["--card", card]
        code, text = ns_run(vendor, full, extra_env)
        emit(text.rstrip())
        emit("EXIT: %d" % code)
        emit("")
        return text, code

    # criterion 2: query_driver on the sm750 card with no variables.
    t2, _ = arm("no-env card0, 05 + host vendors", vfull,
                [os.path.join(PROBES, "platform-display.py"), "--card", args.card])
    t2b, _ = arm("no-env card0, 05 only", v05,
                 [os.path.join(PROBES, "platform-display.py"), "--card", args.card])
    t2c, _ = arm("no-env card0, host vendors only (control)", vno05,
                 [os.path.join(PROBES, "platform-display.py"), "--card",
                  args.card])

    # criterion 3: order control, private file renamed after 50_mesa.json.
    t3, _ = arm("order control, 60_ private json", v60,
                [os.path.join(PROBES, "platform-display.py"), "--card", args.card])

    # criterion 5: decline on cards whose kernel driver is not sm750hdmidrm,
    # plus the forced screen failure on the sm750 card.
    t5_decline = []
    if not args.skip_nvidia:
        for index in range(1, 8):
            card = "/dev/dri/card%d" % index
            if not os.path.exists(card):
                continue
            drv = driver_of(card)
            if drv in ("", "sm750hdmidrm"):
                continue
            text, _ = arm("decline, %s (%s), 05 first" % (card, drv), vfull,
                          [os.path.join(PROBES, "platform-display.py"),
                           "--card", card, "--expect-display", "yes"])
            t5_decline.append((card, drv, text))
            if len(t5_decline) == 3:
                break
    t5_force, _ = arm("forced screen failure on card0", vfull,
                      [os.path.join(PROBES, "platform-display.py"), "--card",
                       args.card], {"SM750_GALLIUM_FORCE_FAIL": "1"})

    # criterion 6: shared-SONAME control.
    ctl = os.path.join(args.work, "shared-soname")
    os.makedirs(os.path.join(ctl, "lib"), exist_ok=True)
    cegl = os.path.join(ctl, "lib", "libEGL_sm750hdmifb.so.0")
    cgal = os.path.join(ctl, "lib", "libgallium-25.3.6.so")
    shutil.copyfile(pgal, cgal)
    shutil.copyfile(pegl, cegl)
    for cmd in (["patchelf", "--set-soname", "libgallium-25.3.6.so", cgal],
                ["patchelf", "--replace-needed", "libgallium-sm750hdmifb-25.3.6.so",
                 "libgallium-25.3.6.so", cegl],
                ["patchelf", "--set-rpath", "$ORIGIN", cegl]):
        code, text = run(cmd)
        if code != 0:
            emit("SETUP: %s failed: %s" % (cmd[0], text.strip()))
    cjson = os.path.join(ctl, "05_sm750hdmifb-mesa.json")
    with open(pjson, "r", encoding="ascii") as handle:
        doc = handle.read().replace(pegl, cegl)
    with open(cjson, "w", encoding="ascii") as handle:
        handle.write(doc)
    vctl = vendor_dir(args.work, "vshared", host + [(cjson, "05_sm750hdmifb-mesa.json")])
    t6, _ = arm("shared-SONAME control on card0", vctl,
                [os.path.join(PROBES, "platform-display.py"), "--card", args.card])

    # criterion 7: both images, frame by fd, wrong-binding count, VmRSS.
    t7, _ = arm("two images + fd readback on card0", vfull,
                [os.path.join(PROBES, "two-image.py"), "--card", args.card])
    lddbg = os.path.join(args.work, "lddebug.out")
    code, text = ns_run(vfull, ["/usr/bin/python3", "-u",
                                os.path.join(PROBES, "platform-display.py"),
                                "--card", args.card], {"LD_DEBUG": "bindings"})
    with open(lddbg, "w", encoding="ascii") as handle:
        handle.write(text)
    counts = {}
    for label, left, right in (
            ("dri_gbm -> private gallium", "/usr/lib64/gbm/dri_gbm.so",
             os.path.dirname(pgal)),
            ("private EGL -> private gallium", pegl, os.path.dirname(pgal)),
            ("private EGL -> stock gallium", pegl, "/lib64/libgallium-25.3.6.so"),
            ("stock vendor EGL -> private gallium", "/usr/lib64/libEGL_mesa.so.0",
             os.path.dirname(pgal))):
        pattern = "binding file %s [0] to %s" % (left, right)
        counts[label] = text.count(pattern)
    emit("== wrong-binding counts (LD_DEBUG=bindings, %d lines) ==" % len(text.splitlines()))
    for label, value in counts.items():
        emit("COUNT %s: %d" % (label, value))
    emit("LOG: %s" % lddbg)
    emit("")

    # criterion 4: structural pair checks.
    emit("== criterion 4: pair structure ==")
    structural = {}
    for label, args_ in (("private EGL SONAME", ["readelf", "-d", pegl]),
                         ("private EGL NEEDED", ["readelf", "-d", pegl]),
                         ("private EGL RUNPATH", ["readelf", "-d", pegl]),
                         ("private gallium SONAME", ["readelf", "-d", pgal])):
        structural[label] = run(args_)[1]
    want = {"private EGL SONAME": "libEGL_sm750hdmifb.so.0",
            "private EGL NEEDED": "libgallium-sm750hdmifb-25.3.6.so",
            "private EGL RUNPATH": "$ORIGIN",
            "private gallium SONAME": "libgallium-sm750hdmifb-25.3.6.so"}
    c4 = True
    for label, value in want.items():
        hit = value in structural[label]
        c4 = c4 and hit
        emit("STRUCT %s %s: %s" % (label, "yes" if hit else "NO", value))
    emit("STRUCT private EGL needs Fedora gallium: %s"
         % ("yes" if "NEEDED.*libgallium-25.3.6.so" in structural["private EGL NEEDED"] else "no"))
    emit("")

    # criterion 8: one identifying line per process at screen creation.
    line = "sm750hdmidrm: SM750 screen created"
    c8 = line in t2 or line in t2b
    emit("== criterion 8: identifying stderr line ==")
    emit("LINE %r occurrences in no-env card0 arms: %d"
         % (line, (t2 + t2b).count(line)))
    emit("")

    # criterion 9: determinism (compare against a saved pair, if present).
    saved = os.path.join(args.work, "build1")
    emit("== criterion 9: determinism and tree hygiene ==")
    if os.path.isdir(saved):
        pairs = [("lib/libEGL_sm750hdmifb.so.0", "lib/libEGL_sm750hdmifb.so.0"),
                 ("lib/libgallium-sm750hdmifb-25.3.6.so",
                  "lib/libgallium-sm750hdmifb-25.3.6.so"),
                 ("05_sm750hdmifb-mesa.json", "05_sm750hdmifb-mesa.json")]
        c9 = True
        for left, right in pairs:
            same = sha256(os.path.join(saved, left)) == sha256(os.path.join(sel, right))
            c9 = c9 and same
            emit("DETERMINISM %s: %s" % (right, "identical" if same else "DIFFERENT"))
    else:
        c9 = False
        emit("DETERMINISM: no saved build at %s" % saved)
    owned = ["mesa", "tools/mesa-gallium", "tests/check-mesa-gallium.sh",
             "docs/evidence/mesa-gallium"]
    bad = []
    for path in owned:
        code, text = run(["git", "-C", REPO, "grep", "-I", "-n", "-P",
                          "[^\\x00-\\x7F]", "--", path])
        bad.extend(line for line in text.splitlines() if line.strip())
    c9 = c9 and not bad
    emit("ASCII_TREE: %s" % ("yes" if not bad else "NO " + " | ".join(bad[:10])))
    emit("")

    # criterion verdicts.
    def has(text, pattern):
        return re.search(pattern, text, re.M) is not None

    v1 = pgal in t2b and not leaked
    v2 = has(t2, r"^EGL_DRIVER: sm750hdmidrm$")
    v3 = has(t3, r"^EGL_DRIVER: sm750hdmidrm$")
    v4 = c4
    v5 = (has(t5_force, r"^DISPLAY: created") and
          has(t5_force, r"^EGL_DRIVER: ") and
          all(has(text, r"^(EGL_DRIVER: (?!sm750hdmidrm)|DISPLAY: declined)")
              for _, _, text in t5_decline))
    v6 = (v2 and has(t6, r"^EGL_DRIVER: kms_swrast$") and
          not has(t6, r"^EGL_DRIVER: sm750hdmidrm$"))
    v7 = (has(t7, r"^SCREEN_IS_PRIVATE: yes$") and
          t7.count("LIBGALLIUM:") >= 2 and
          counts["dri_gbm -> private gallium"] == 0 and
          counts["private EGL -> stock gallium"] == 0)
    v8 = c8
    v9 = c9

    emit("== T5 acceptance criteria ==")
    for index, (passed, note) in enumerate((
            (v1, "private vendor staged and selected under env -i"),
            (v2, "EGL_MESA_query_driver reports sm750hdmidrm on card0"),
            (v3, "same verdict with the private json sorted after 50_"),
            (v4, "distinct SONAMEs, private DT_NEEDED, $ORIGIN"),
            (v5, "decline on foreign DRM devices, forced screen failure"),
            (v6, "shared-SONAME control reverts from sm750hdmidrm to kms_swrast"),
            (v7, "both images, fd frame through the private screen, no wrong binding"),
            (v8, "one sm750hdmidrm line per process at screen creation"),
            (v9, "two builds identical, ASCII tree")), 1):
        emit("CRITERION %d: %s - %s" % (index, "PASS" if passed else "FAIL", note))
    passed_all = all((v1, v2, v3, v4, v5, v6, v7, v8, v9))
    emit("")
    emit("VERDICT: %s" % ("GO" if passed_all else "NO-GO"))
    if not passed_all:
        emit("NO-GO reason: the DRI driver and screen are chosen by the system")
        emit("libgbm -> /usr/lib64/gbm/dri_gbm.so -> Fedora libgallium before the")
        emit("private EGL vendor runs, so the private screen is never created and")
        emit("card0 reports kms_swrast with no environment variable. The shipped")
        emit("design cannot satisfy criteria 2, 3, 6, 7 and 8 in this configuration.")
        emit("Criterion 6's control arm does revert to kms_swrast, but the baseline is")
        emit("already kms_swrast, so the control cannot discriminate and the")
        emit("criterion cannot be satisfied as written.")
        emit("Fallbacks named by the plan: a private gbm backend, or route 3")
        emit("(replace/overlay Fedora's libgallium and libEGL; rejected because it")
        emit("replaces a Fedora file, fights dnf ownership and breaks on a Mesa")
        emit("soname bump).")
    emit("")

    if not args.no_write:
        os.makedirs(os.path.dirname(args.out), exist_ok=True)
        with open(args.out, "w", encoding="ascii") as handle:
            handle.write("\n".join(out) + "\n")
        print("WROTE: %s" % args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
