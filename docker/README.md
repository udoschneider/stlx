# Build container

`Dockerfile` builds the image the kernel and user space are compiled in. It is
nugget-linux's `docker/Dockerfile` (GPL-2.0) with the toolchain tuple renamed
to `m68k-atarist-uclinux-uclibc`. Run it with podman or docker:

```sh
podman build -t stlx-build docker
```

The image holds two compilers:

- Debian's `gcc-m68k-linux-gnu`, inherited from nugget-linux. It must not
  compile the kernel: GCC's `m68k/linux.h` forces `STRICT_ALIGNMENT` to 0, so it
  emits long stores to odd addresses, which a 68000 answers with an address
  error. It is kept for host-side odds and ends only.
- crosstool-ng, patched so that m68k may be built without an MMU, which builds
  the uClinux toolchain (gcc with `patches/gcc/`, uClibc-ng, elf2flt, bFLT with
  separate data). `tools/kbuild.sh` compiles the kernel with it,
  `tools/userbuild.sh` the programs in `userland/` (static uClibc-ng, bFLT;
  see that script for the link flags libgcc needs on a 68000) and
  `tools/busybox-build.sh` BusyBox. Both link against a second uClibc-ng
  without threads, which `tools/uclibc-build.sh` builds with this toolchain
  into `build/uclibc/sysroot`; the toolchain's own, with threads, takes too
  much memory in every process. Build the toolchain once:

```sh
tools/toolchain-build.sh          # about 20 minutes, into the volume stlx-xtools
```

`--userns=keep-id` makes the container's `build` user your own uid, so files
written to mounted directories stay yours. `patches/` holds the gcc patch the
toolchain build applies (`-mstrict-align` honoured for uClinux).

## A second compiler: gcc68k

`tools/toolchain-build.sh gcc68k` builds the same toolchain with
[joolzg's patches](https://github.com/joolzg/gcc-68k) for the 68000 on top: smaller and faster code, and
fixes for bugs of GCC. It goes into its own volume, `stlx-xtools-gcc68k`. The patches are fetched at the
commit in `gcc68k/COMMIT` and checked against `gcc68k/SHA256SUMS`; they are not in this repository.

`STLX_CC=gcc68k` in front of any build or test script uses it. How the switch works and how the two compare:
`project/reference/build-and-test.md` § "The second compiler".
