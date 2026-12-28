# SSH from the ST

`ssh` on stlx: how to use it, what it costs, how the random seed works, and what to check when it
fails. It needs the network: `project/reference/networking.md`.

## Use

```
slipup
ssh user@host              # a session
ssh user@host uname -a     # one command; its exit status is ssh's
ssh -p 2222 user@host
ssh-keygen                 # makes /root/.ssh/id_dropbear, prints the public half
```

- **The first use asks you to type some keys**, at an uneven pace, until a line of dots is full. See
  "The random seed".
- **The host key question** (`y/n`) comes once per host. After that a changed key ends the connection.
  Known hosts go by name or address, not by port.
- **Password and key logins both work.** For a key, put the line `ssh-keygen` prints into
  `~/.ssh/authorized_keys` on the other machine. ssh uses the key by itself.
- **The other machine must offer** Ed25519 host keys, `curve25519-sha256` and `chacha20-poly1305`. A
  standard OpenSSH server does. RSA keys, ECDSA, AES, port forwarding and agents are not built in.
- The key exchange is not post-quantum: those methods take minutes on this CPU. Recent OpenSSH versions
  may warn about that.
- A command given to ssh can have about 4000 characters.
- To reach the PC that runs `slip-host.py` itself: `ssh user@10.0.2.2`.

There is no SSH server, no `scp` and no `sftp`. For a file: `ssh user@host cat file > file`.

## Time

Measured in Hatari with a key login:

| | 16 MHz, cache on | 8 MHz |
| --- | --- | --- |
| `ssh host command`, start to end | 47 s | 89 s |
| one X25519 (two per login) | 6.7 s | 12.5 s |
| checking the server's signature | 10.5 s | 20 s |
| signing with the user's key (not for a password) | 12 s | 23 s |

OpenSSH ends a login after 120 s (`LoginGraceTime`). Both fit on paper, but Hatari ran faster than real
time, so **that limit has not been tested on a real machine**. At 8 MHz a slow answer to the password
prompt can use up the rest; raise the limit on the server if it does.

## Memory

- ssh runs on the kernel with networking only: start Linux with `NETLINUX.TTP`.
- `dbclient` needs 124 KB for its text in one piece, and 32 KB for data and stack.
- The first ssh leaves `ssh-hold` behind. It keeps that text loaded, and the kernel shares it with every
  later ssh. Before kernel patch 0022, which takes any long enough row of
  free pages, one start in five or so found no aligned block without it. It costs about 130 KB until it is
  killed (`ps`, `kill`) or the machine is shut down.
- With `sl0` up, a shell and `ssh-hold`, `MemAvailable` is about 250 KB while `free` runs.
- "no 128 KB of memory in one piece": exit the shells on Alt+F2 and Alt+F3, or reboot and use ssh early.

## The random seed

An ST has nothing unpredictable to offer after it starts, and keys made from predictable numbers
protect nothing. `userland/ssh.c`, which runs as `ssh` and `ssh-keygen`, takes care of it:

1. It reads `/etc/random-seed`, deletes it, and only then lets the kernel count on it.
2. It gets a new seed from the kernel and stores that. No seed is used twice, even after a power cut.
3. Without a seed file it asks for 64 keys. Their times, measured to 81 µs, are the seed; 4 bits
   are counted for each. A held key doesn't count.

- **No image or archive contains a seed**, or every machine would have the same one.
  `tools/ssh-test.sh` checks that.
- **If you copy an installed disk to a second machine, delete `/etc/random-seed` and
  `/root/.ssh/id_dropbear` on the copy.**
- On a read-only root the seed can't be replaced, so ssh refuses to run.
- Don't start `/usr/libexec/dbclient` or `dropbearkey` directly to make keys: they skip all this.

## How it is built

`tools/dropbear-build.sh` builds Dropbear 2026.95 from a tarball with a pinned checksum.

- **Options:** `userland/dropbear/localoptions.h`. Dropbear reads that file only from its build
  directory; in the source directory it is ignored without a word.
- **Size:** link-time optimisation keeps the text below 128 KB. The build fails above that.
- **The arithmetic:** `userland/dropbear/patches/0001-curve25519-68000.patch` replaces the field multiply
  in `curve25519.c`. The original did 256 multiplications of 64-bit numbers, which took 90 s per
  X25519. The patch uses the 68000's 16 × 16 bit multiply in assembly, a separate square, a cheaper
  point doubling, and one combined computation for verifying. Secret values decide no branch and no
  address, as in the original.
- **The kernel:** patch 0021 frees the whole page cache, if need be, for a program's large block, and
  patch 0022 accepts free pages in a row that aren't an aligned block.

This is our own change to cryptographic code. It has been compared with the original and with the RFC
test vectors, as below, but nobody else has reviewed it.

## Testing

```sh
tools/dropbear-build.sh -H    # the patch's C code on the PC, 100,000 random products
tools/ssh-test.sh             # typed on the ST in Hatari, against this machine's sshd
```

`ssh-test.sh` makes the seed and a key, logs in with a terminal, runs a command, checks that another host
key is refused, and runs `curvetest`: the assembly against the original on the ST, and the vectors of
RFC 7748 and RFC 8032. `curvetest` is in `build/dropbear/`, not on the disk.

Checked once by hand, not by the script: a password login, with a wrong password first (2026-12-28).

## Open

- Nothing here has run on a real machine or a real serial line.
