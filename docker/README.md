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
podman volume create stlx-xtools; podman volume create stlx-src
podman run --rm --userns=keep-id -v stlx-xtools:/home/build/x-tools -v stlx-src:/home/build/src \
  -v "$PWD/build/toolchain-work:/home/build/work" -v "$PWD/docker:/scripts:ro" \
  stlx-build /scripts/build-toolchain.sh
```

`--userns=keep-id` makes the container's `build` user your own uid, so files
written to mounted directories stay yours. `patches/` holds the gcc patch the
toolchain build applies (`-mstrict-align` honoured for uClinux).
