#!/usr/bin/env python3
"""Fold an overlayfs upper directory into an unpacked squashfs layer, keeping layer semantics.

    sudo python3 -I overlay-merge.py UPPER TARGET

UPPER  is the overlay upper dir left after installing packages on top of the layer.
TARGET is the unsquashed layer. Afterwards TARGET is the new layer: new and changed files
are copied in, deletions stay as overlay whiteouts (0/0 character devices), and directories
that apt replaced wholesale stay marked opaque, so the stacked layers still add up correctly.
Must run as root (devices, owners and trusted.* attributes).
"""
import os
import shutil
import stat
import sys

OPAQUE = "trusted.overlay.opaque"


def xattrs(path):
    out = {}
    try:
        names = os.listxattr(path, follow_symlinks=False)
    except OSError:
        return out
    for n in names:
        if n.startswith("trusted.overlay.") and n != OPAQUE:
            continue  # bookkeeping that only means something to the live overlay mount
        try:
            out[n] = os.getxattr(path, n, follow_symlinks=False)
        except OSError:
            pass
    return out


def is_whiteout(st):
    return stat.S_ISCHR(st.st_mode) and st.st_rdev == 0


def remove(path):
    if os.path.lexists(path):
        if os.path.isdir(path) and not os.path.islink(path):
            shutil.rmtree(path)
        else:
            os.unlink(path)


def copy_meta(src, dst, st):
    os.lchown(dst, st.st_uid, st.st_gid)
    if not stat.S_ISLNK(st.st_mode):
        os.chmod(dst, stat.S_IMODE(st.st_mode))
    for n, v in xattrs(src).items():
        try:
            os.setxattr(dst, n, v, follow_symlinks=False)
        except OSError:
            pass
    os.utime(dst, ns=(st.st_atime_ns, st.st_mtime_ns), follow_symlinks=False)


def place(src, dst):
    st = os.lstat(src)
    if stat.S_ISDIR(st.st_mode):
        opaque = xattrs(src).get(OPAQUE) == b"y"
        if opaque or (os.path.lexists(dst) and not os.path.isdir(dst)) or os.path.islink(dst):
            remove(dst)
        if not os.path.lexists(dst):
            os.mkdir(dst)
        return st  # metadata after children are written
    remove(dst)
    if is_whiteout(st):
        os.mknod(dst, stat.S_IFCHR | 0o000, 0)
    elif stat.S_ISLNK(st.st_mode):
        os.symlink(os.readlink(src), dst)
    elif stat.S_ISREG(st.st_mode):
        shutil.copyfile(src, dst, follow_symlinks=False)
    elif stat.S_ISCHR(st.st_mode) or stat.S_ISBLK(st.st_mode) or stat.S_ISFIFO(st.st_mode):
        os.mknod(dst, st.st_mode, st.st_rdev)
    else:
        return None  # sockets: skip
    copy_meta(src, dst, st)
    return None


def main(upper, target):
    if os.geteuid() != 0:
        sys.exit("overlay-merge.py must run as root")
    dirs = []
    for dirpath, dirnames, filenames in os.walk(upper, topdown=True):
        rel = os.path.relpath(dirpath, upper)
        tdir = target if rel == "." else os.path.join(target, rel)
        for name in dirnames + filenames:
            s = os.path.join(dirpath, name)
            d = os.path.join(tdir, name)
            st = place(s, d)
            if st is not None:
                dirs.append((s, d, st))
        # don't descend into symlinked dirs
        dirnames[:] = [n for n in dirnames if not os.path.islink(os.path.join(dirpath, n))]
    for s, d, st in reversed(dirs):
        copy_meta(s, d, st)


if __name__ == "__main__":
    main(os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]))
