# macOS 專用：產生一份 lean 執行期函式庫的修補副本（native/build/leanrt-patched/libleanrt.a）。
# 把 thread.cpp.o 中 lean_run_main 的定義降為 local symbol，讓 native/c/leanai_gui_shim.c
# 的同名覆寫可以生效。macOS 的 ld64.lld 沒有 Linux 連結時用的
# --allow-multiple-definition，也忽略了 -multiply_defined suppress，所以改用此法。
# 用法：python3 patch_leanrt.py <lean-toolchain-prefix> <輸出目錄>
import os
import shutil
import struct
import subprocess
import sys
import tempfile

tc = sys.argv[1]
outdir = sys.argv[2]
src = os.path.join(tc, "lib", "lean", "libleanrt.a")
ar = os.path.join(tc, "bin", "llvm-ar")

os.makedirs(outdir, exist_ok=True)
dst = os.path.abspath(os.path.join(outdir, "libleanrt.a"))

with tempfile.TemporaryDirectory() as tmp:
    member = os.path.join(tmp, "thread.cpp.o")  # 成員名稱需與 archive 內一致
    with open(member, "wb") as f:
        f.write(subprocess.run([ar, "p", src, "thread.cpp.o"],
                               check=True, stdout=subprocess.PIPE).stdout)

    data = bytearray(open(member, "rb").read())
    assert struct.unpack_from("<I", data, 0)[0] == 0xfeedfacf  # MH_MAGIC_64
    ncmds = struct.unpack_from("<I", data, 16)[0]
    off = 32
    found = 0
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x2:  # LC_SYMTAB
            symoff, nsyms, stroff, strsize = struct.unpack_from("<IIII", data, off + 8)
            strtab = bytes(data[stroff:stroff + strsize])
            for i in range(nsyms):
                e = symoff + i * 16
                n_strx = struct.unpack_from("<I", data, e)[0]
                name = strtab[n_strx:strtab.index(b"\0", n_strx)].decode()
                if name == "_lean_run_main":
                    data[e + 4] &= ~0x01  # 清除 N_EXT：降為 local symbol
                    found += 1
        off += cmdsize
    if found == 0:
        sys.exit("patch_leanrt: lean_run_main not found in " + member)
    open(member, "wb").write(data)

    shutil.copyfile(src, dst)
    subprocess.run([ar, "r", dst, "thread.cpp.o"], cwd=tmp, check=True)

print("built: leanrt-patched/libleanrt.a (lean_run_main demoted)")
