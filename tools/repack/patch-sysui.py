#!/usr/bin/env python3
"""Make typing the PIN on the lock screen smooth: a change of 4 bytes in SystemUI.apk.

While a key of the PIN pad is pressed its digit gets wider and narrower again. NumPadAnimator does
that with TextView.setTextScaleX(), which asks for a new layout, so every frame of the animation
lays out the whole lock screen: about 150 ms on this phone. View.setScaleX() widens the digit when
it is drawn and needs no layout. Both take a float and return nothing, so changing the method in the
two calls is enough.

usage: patch-sysui.py <SystemUI.apk> <out.apk>     (out.apk has to be signed again)
"""
import hashlib
import struct
import sys
import zipfile
import zlib

CLASS = "Lcom/android/keyguard/NumPadAnimator$$ExternalSyntheticLambda0;"
METHOD = "onAnimationUpdate"
OLD = ("Landroid/widget/TextView;", "setTextScaleX", ("V", ("F",)))
NEW = ("Landroid/view/View;", "setScaleX", ("V", ("F",)))
CALLS = 2


class Dex:
    def __init__(self, data):
        self.d = bytearray(data)
        if self.d[:4] != b"dex\n" or not self.sums_ok():
            sys.exit("classes.dex: not a dex file, or a damaged one")

    def u16(self, o):
        return struct.unpack_from("<H", self.d, o)[0]

    def u32(self, o):
        return struct.unpack_from("<I", self.d, o)[0]

    def uleb(self, o):
        r = s = 0
        while True:
            b = self.d[o]
            r |= (b & 0x7F) << s
            o, s = o + 1, s + 7
            if not b & 0x80:
                return r, o

    def string(self, i):
        _, o = self.uleb(self.u32(self.u32(60) + 4 * i))
        return self.d[o:self.d.index(0, o)].decode("utf-8", "replace")

    def type(self, i):
        return self.string(self.u32(self.u32(68) + 4 * i))

    def proto(self, i):
        o = self.u32(76) + 12 * i
        p = self.u32(o + 8)
        args = tuple(self.type(self.u16(p + 4 + 2 * k)) for k in range(self.u32(p))) if p else ()
        return self.type(self.u32(o + 4)), args

    def method(self, i):
        o = self.u32(92) + 8 * i
        return self.type(self.u16(o)), self.string(self.u32(o + 4)), self.proto(self.u16(o + 2))

    def method_index(self, wanted):
        for i in range(self.u32(88)):
            if self.string(self.u32(self.u32(92) + 8 * i + 4)) == wanted[1] and self.method(i) == wanted:
                return i
        sys.exit("classes.dex: no method %s.%s" % wanted[:2])

    def code(self, cls, name):
        """offset and length in bytes of the code of a method"""
        for i in range(self.u32(96)):
            c = self.u32(100) + 32 * i
            if self.type(self.u32(c)) != cls:
                continue
            o, n = self.u32(c + 24), []
            for _ in range(4):
                v, o = self.uleb(o)
                n.append(v)
            for _ in range(2 * (n[0] + n[1])):
                _, o = self.uleb(o)
            for count in n[2:]:
                m = 0
                for _ in range(count):
                    diff, o = self.uleb(o)
                    _, o = self.uleb(o)
                    code, o = self.uleb(o)
                    m += diff
                    if self.method(m)[1] == name and code:
                        return code + 16, 2 * self.u32(code + 12)
        sys.exit("classes.dex: no %s in %s" % (name, cls))

    def sums(self):
        sha1 = hashlib.sha1(bytes(self.d[32:])).digest()
        return sha1, zlib.adler32(sha1 + bytes(self.d[32:]))

    def sums_ok(self):
        return (bytes(self.d[12:32]), self.u32(8)) == self.sums()


def patch(data):
    dex = Dex(data)
    old, new = dex.method_index(OLD), dex.method_index(NEW)
    # invoke-virtual {two registers}, method
    call = struct.pack("<HH", 0x206E, old)
    all_calls = [o for o in range(0, len(dex.d) - 4, 2) if dex.d[o:o + 4] == call]
    start, length = dex.code(CLASS, METHOD)
    calls = [o for o in range(start, start + length, 2) if dex.d[o:o + 4] == call]
    if len(calls) != CALLS or calls != all_calls:
        sys.exit("classes.dex: %d calls of %s in the animation, %d in all" % (len(calls), OLD[1], len(all_calls)))
    for o in calls:
        struct.pack_into("<H", dex.d, o + 2, new)
    sha1, adler = dex.sums()
    dex.d[12:32] = sha1
    struct.pack_into("<I", dex.d, 8, adler)
    return bytes(dex.d)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    apk = bytearray(open(sys.argv[1], "rb").read())
    with zipfile.ZipFile(sys.argv[1]) as z:
        info = z.getinfo("classes.dex")
        old, central = z.read(info), z.start_dir
        before = sorted(i.header_offset for i in z.infolist())
    # it is stored and keeps its size: write it where it is, so that nothing else in the apk moves
    if info.compress_type or info.flag_bits & 8 or info.file_size != info.compress_size:
        sys.exit("classes.dex: compressed, or its sizes aren't in front of it")
    h = info.header_offset
    name, extra = struct.unpack_from("<HH", apk, h + 26)
    start = h + 30 + name + extra
    if apk[start:start + len(old)] != old or struct.unpack_from("<I", apk, h + 14)[0] != info.CRC:
        sys.exit("classes.dex: not where the zip says")
    new = patch(old)
    assert len(new) == len(old)
    apk[start:start + len(new)] = new
    crc = zlib.crc32(new)
    struct.pack_into("<I", apk, h + 14, crc)
    c = central
    while apk[c:c + 4] == b"PK\1\2":
        n, x, m = struct.unpack_from("<HHH", apk, c + 28)
        if apk[c + 46:c + 46 + n] == b"classes.dex":
            struct.pack_into("<I", apk, c + 16, crc)
        c += 46 + n + x + m
    with open(sys.argv[2], "wb") as f:
        f.write(apk)
    with zipfile.ZipFile(sys.argv[2]) as z:
        assert z.read("classes.dex") == new and before == sorted(i.header_offset for i in z.infolist())
    print("SystemUI: %d calls changed from %s to %s" % (CALLS, OLD[1], NEW[1]))


if __name__ == "__main__":
    main()
