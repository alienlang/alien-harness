;;; src/sandbox_helper/linux_sandbox_a64.als -- Zero-libc, zero-Python, Pure Typed Alien-S
;;; Linux AArch64 kernel sandbox helper (Landlock LSM ABI v3-v6 + seccomp-BPF + close_range).
;;; Built with: alien --alien-s --allow-syscall --target aarch64-linux --out-obj ...
;;; Linked with: ld -nostdlib -static -e sbx_entry

(const-bytes s_cmdline "/proc/self/cmdline")
(const-bytes s_environ "/proc/self/environ")
(const-bytes s_procfd "/proc/self/fd")
(const-bytes s_devnull "/dev/null")
(const-bytes s_binsh "/bin/sh")
(const-bytes s_dashc "-c")
(const-bytes s_empty "")
(const-bytes s_tmpdir_eq "TMPDIR=")
(const-bytes s_home_eq "HOME=")
(const-bytes s_p_ll "probe-landlock")
(const-bytes s_p_afu "probe-afunix")
(const-bytes s_p_net "probe-allnet")
(const-bytes s_e_afu "exec-afunix")
(const-bytes s_e_ll "exec-landlock")
(const-bytes s_ro0 "/bin")
(const-bytes s_ro1 "/sbin")
(const-bytes s_ro2 "/lib")
(const-bytes s_ro3 "/lib64")
(const-bytes s_ro4 "/usr")
(const-bytes s_ro5 "/etc")
(const-bytes s_ro6 "/opt")
(const-bytes s_ro7 "/dev/urandom")
(const-bytes s_ro8 "/dev/random")
(const-bytes s_rw0 "/dev/null")
(const-bytes s_rw1 "/dev/zero")
(const-bytes s_probe_sock "/tmp/ah.sock")

;; Cast raw integer address to mutable byte pointer.
(def- as_u8p ((addr i64)) -> (values (ptr u8 mut) i64)
  (return (values addr 0)))

;; Cast raw integer address to mutable u64 pointer.
(def- as_u64p ((addr i64)) -> (values (ptr u64 mut) i64)
  (return (values addr 0)))

;; Write little-endian u16 at byte offset off inside slab base.
(def- wr_u16 ((base i64) (off i64) (v i64)) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p (+ base off))
    (ptr-put-u8! p 0 (bit-and v 255))
    (ptr-put-u8! p 1 (bit-and (shr v 8) 255))
    (return 0)))

;; Write little-endian u32 at byte offset off inside slab base.
(def- wr_u32 ((base i64) (off i64) (v i64)) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p (+ base off))
    (ptr-put-u8! p 0 (bit-and v 255))
    (ptr-put-u8! p 1 (bit-and (shr v 8) 255))
    (ptr-put-u8! p 2 (bit-and (shr v 16) 255))
    (ptr-put-u8! p 3 (bit-and (shr v 24) 255))
    (return 0)))

;; Write little-endian u64 at byte offset off inside slab base.
(def- wr_u64 ((base i64) (off i64) (v i64)) -> i64
  (call-leaf wr_u32 base off v)
  (call-leaf wr_u32 base (+ off 4) (shr v 32))
  (return 0))

;; Read little-endian u16 at byte offset off inside slab base.
(def- rd_u16 ((base i64) (off i64)) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p (+ base off))
    (return (bit-or (ptr-load-u8 p 0) (shl (ptr-load-u8 p 1) 8)))))

;; Read little-endian u32 at byte offset off inside slab base.
(def- rd_u32 ((base i64) (off i64)) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p (+ base off))
    (return (bit-or (bit-or (ptr-load-u8 p 0) (shl (ptr-load-u8 p 1) 8))
                    (bit-or (shl (ptr-load-u8 p 2) 16) (shl (ptr-load-u8 p 3) 24))))))

;; Read little-endian u64 at byte offset off inside slab base.
(def- rd_u64 ((base i64) (off i64)) -> i64
  (let* ((lo i64 (call-leaf rd_u32 base off))
        (hi i64 (call-leaf rd_u32 base (+ off 4))))
    (return (bit-or lo (shl hi 32)))))

;; Copy immutable const-bytes into slab at off and return absolute pointer base + off.
(def- cp_lit ((base i64) (off i64) (src (slice u8))) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p (+ base off))
    (let* ((i i64 0) (n i64 (len src)))
      (while (< i n)
        (ptr-put-u8! p i (at src i))
        (set! i (+ i 1)))
      (ptr-put-u8! p n 0))
    (return (+ base off))))

;; Compute NUL-terminated C-string length starting at addr (bounded by maxn).
(def- cstr_len ((addr i64) (maxn i64)) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p addr)
    (let* ((i i64 0))
      (while (and (< i maxn) (!= (ptr-load-u8 p i) 0))
        (set! i (+ i 1)))
      (return i))))

;; Compare NUL-terminated C-string at addr against exact const-bytes lit (1 if equal, else 0).
(def- cstr_eq_lit ((addr i64) (lit (slice u8))) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p addr)
    (let* ((n i64 (len lit)) (i i64 0))
      (while (< i n)
        (if (!= (ptr-load-u8 p i) (at lit i)) (return 0))
        (set! i (+ i 1)))
      (return (if (= (ptr-load-u8 p n) 0) 1 0)))))

;; Check whether C-string at addr starts with const-bytes pfx (1 if yes, else 0).
(def- cstr_has_pfx ((addr i64) (pfx (slice u8))) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p addr)
    (let* ((n i64 (len pfx)) (i i64 0))
      (while (< i n)
        (if (!= (ptr-load-u8 p i) (at pfx i)) (return 0))
        (set! i (+ i 1)))
      (return 1))))

;; Parse unsigned decimal integer from C-string at addr (returns -1 on invalid/empty).
(def- parse_u64 ((addr i64)) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p addr)
    (let* ((i i64 0) (acc i64 0))
      (if (= (ptr-load-u8 p 0) 0) (return -1))
      (while (!= (ptr-load-u8 p i) 0)
        (let* ((c i64 (ptr-load-u8 p i)))
          (if (or (< c 48) (> c 57)) (return -1))
          (if (> acc 922337203685477580) (return -1))
          (set! acc (+ (* acc 10) (- c 48)))
          (set! i (+ i 1))))
      (return acc))))

;; Read entire pseudo-file path into slab[dst..dst+cap-1] and return bytes read (-1 on error).
(def- read_proc_file ((base i64) (path_addr i64) (dst_off i64) (cap i64)) -> i64
  (let* ((fd i64 (linux-syscall 56 -100 path_addr 0x80000 0)))
    (if (< fd 0) (return -1))
    (let* ((tot i64 0) (done i64 0))
      (while (and (= done 0) (< tot (- cap 1)))
        (let* ((r i64 (linux-syscall 63 fd (+ (+ base dst_off) tot) (- (- cap 1) tot))))
          (if (<= r 0) (set! done 1) (set! tot (+ tot r)))))
      (let* ((extra i64 (if (>= tot (- cap 1))
                          (linux-syscall 63 fd (+ (+ base dst_off) (- cap 1)) 1)
                          0))
             (_c i64 (linux-syscall 57 fd)))
        (if (> extra 0) (return -1))
        (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p (+ base dst_off))
          (ptr-put-u8! p tot 0)
          (return tot))))))

;; Split NUL-delimited buffer slab[buf_off..buf_off+n] into pointer table at tbl_off; return count.
(def- split_nul_ptrs ((base i64) (buf_off i64) (n i64) (tbl_off i64) (max_cnt i64)) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p (+ base buf_off))
    (let* ((i i64 0) (cnt i64 0))
      (while (and (< i n) (< cnt max_cnt))
        (call-leaf wr_u64 base (+ tbl_off (* cnt 8)) (+ (+ base buf_off) i))
        (set! cnt (+ cnt 1))
        (while (and (< i n) (!= (ptr-load-u8 p i) 0))
          (set! i (+ i 1)))
        (set! i (+ i 1)))
      (call-leaf wr_u64 base (+ tbl_off (* cnt 8)) 0)
      (return cnt))))

;; Emit one 8-byte struct sock_filter instruction at bpf_off + idx*8.
(def- bpf_emit ((base i64) (bpf_off i64) (idx i64) (code i64) (jt i64) (jf i64) (k i64)) -> i64
  (let* ((o i64 (+ bpf_off (* idx 8))))
    (call-leaf wr_u16 base o code)
    (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p (+ base o))
      (ptr-put-u8! p 2 (bit-and jt 255))
      (ptr-put-u8! p 3 (bit-and jf 255)))
    (call-leaf wr_u32 base (+ o 4) k)
    (return (+ idx 1))))

;; Install seccomp-BPF filter blocking compat arch, x32 ABI, io_uring, pidfd_getfd, and ALL
;; socket/socketpair families except AF_INET (2) and AF_INET6 (10) (blocks AF_UNIX, AF_VSOCK, etc.).
(def- install_seccomp_afunix ((base i64)) -> i64
  (let* ((r0 i64 (linux-syscall 167 38 1 0 0 0)))
    (if (!= r0 0) (return -1))
    (let* ((bo i64 313000) (i i64 0))
      ;; 0..1: check AUDIT_ARCH_AARCH64 -> deny(32) on mismatch
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 4))          ;; 0: ld arch
      (set! i (call-leaf bpf_emit base bo i 0x15 0 30 0xc00000b7)) ;; 1: != -> 32
      ;; 2..4: reject x32 ABI (nr & 0x40000000 != 0 -> deny(32))
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 0))          ;; 2: ld nr
      (set! i (call-leaf bpf_emit base bo i 0x54 0 0 0x40000000)) ;; 3: and x32
      (set! i (call-leaf bpf_emit base bo i 0x15 0 27 0))         ;; 4: !=0 -> 32
      ;; 5: reload nr
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 0))          ;; 5: ld nr
      ;; 6..9: deny io_uring_{setup,enter,register} (425..427) + pidfd_getfd (438) -> 32
      (set! i (call-leaf bpf_emit base bo i 0x15 25 0 425))       ;; 6: -> 32
      (set! i (call-leaf bpf_emit base bo i 0x15 24 0 426))       ;; 7: -> 32
      (set! i (call-leaf bpf_emit base bo i 0x15 23 0 427))       ;; 8: -> 32
      (set! i (call-leaf bpf_emit base bo i 0x15 22 0 438))       ;; 9: -> 32
      ;; 10..11: socket(198) -> chk_sock(13); socketpair(199) -> chk_sp(18); else allow(12)
      (set! i (call-leaf bpf_emit base bo i 0x15 2 0 198))        ;; 10: -> 13
      (set! i (call-leaf bpf_emit base bo i 0x15 6 0 199))        ;; 11: -> 18
      (set! i (call-leaf bpf_emit base bo i 0x06 0 0 0x7fff0000)) ;; 12: allow
      ;; chk_sock (13..17): allow ONLY AF_INET(2) or AF_INET6(10) with arg0_hi == 0
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 20))         ;; 13: ld arg0_hi
      (set! i (call-leaf bpf_emit base bo i 0x15 0 17 0))         ;; 14: !=0 -> 32
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 16))         ;; 15: ld arg0_lo
      (set! i (call-leaf bpf_emit base bo i 0x15 16 0 2))         ;; 16: ==2 -> 33 (allow)
      (set! i (call-leaf bpf_emit base bo i 0x15 15 14 10))       ;; 17: ==10 -> 33 (allow), else 32 (deny)
      ;; chk_sp (18..31): allow anonymous local socketpair(AF_UNIX, SOCK_STREAM, 0) for Node/asyncio
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 16))         ;; 18: ld arg0_lo
      (set! i (call-leaf bpf_emit base bo i 0x15 0 12 1))         ;; 19: !=1 -> 32
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 20))         ;; 20: ld arg0_hi
      (set! i (call-leaf bpf_emit base bo i 0x15 0 10 0))         ;; 21: !=0 -> 32
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 24))         ;; 22: ld arg1_lo
      (set! i (call-leaf bpf_emit base bo i 0x54 0 0 0xfff7f7ff)) ;; 23: and ~(NONBLOCK|CLOEXEC)
      (set! i (call-leaf bpf_emit base bo i 0x15 0 7 1))          ;; 24: !=1 (SOCK_STREAM) -> 32
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 28))         ;; 25: ld arg1_hi
      (set! i (call-leaf bpf_emit base bo i 0x15 0 5 0))          ;; 26: !=0 -> 32
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 32))         ;; 27: ld arg2_lo
      (set! i (call-leaf bpf_emit base bo i 0x15 0 3 0))          ;; 28: !=0 -> 32
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 36))         ;; 29: ld arg2_hi
      (set! i (call-leaf bpf_emit base bo i 0x15 0 1 0))          ;; 30: !=0 -> 32
      (set! i (call-leaf bpf_emit base bo i 0x06 0 0 0x7fff0000)) ;; 31: allow
      ;; 32: deny EPERM (0x00050001)
      (set! i (call-leaf bpf_emit base bo i 0x06 0 0 0x00050001)) ;; 32
      ;; 33: allow (0x7fff0000)
      (set! i (call-leaf bpf_emit base bo i 0x06 0 0 0x7fff0000)) ;; 33
      (call-leaf wr_u16 base 312960 i)
      (call-leaf wr_u16 base 312962 0)
      (call-leaf wr_u32 base 312964 0)
      (call-leaf wr_u64 base 312968 (+ base bo))
      (return (linux-syscall 167 22 2 (+ base 312960) 0 0)))))

;; Install seccomp-BPF filter denying compat arch, x32 ABI, all external sockets/IPC, io_uring,
;; and pidfd_getfd while allowing ONLY anonymous local socketpair(AF_UNIX, SOCK_STREAM, 0) + null-dest sendto.
(def- install_seccomp_allnet ((base i64)) -> i64
  (let* ((r0 i64 (linux-syscall 167 38 1 0 0 0)))
    (if (!= r0 0) (return -1))
    (let* ((bo i64 313000) (i i64 0))
      ;; deny is at idx 45, allow is at idx 46
      ;; 0..1: check AUDIT_ARCH_AARCH64
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 4))          ;; 0: ld arch
      (set! i (call-leaf bpf_emit base bo i 0x15 0 43 0xc00000b7)) ;; 1: != -> 45
      ;; 2..4: reject x32 ABI (nr & 0x40000000 != 0 -> 45)
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 0))          ;; 2: ld nr
      (set! i (call-leaf bpf_emit base bo i 0x54 0 0 0x40000000)) ;; 3: and x32
      (set! i (call-leaf bpf_emit base bo i 0x15 0 40 0))         ;; 4: !=0 -> 45
      ;; 5: reload nr
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 0))          ;; 5: ld nr
      ;; 6..18: 13 denied syscalls -> 45 (jt = 45 - (idx + 1))
      (set! i (call-leaf bpf_emit base bo i 0x15 38 0 198))        ;; 6: socket
      (set! i (call-leaf bpf_emit base bo i 0x15 37 0 203))        ;; 7: connect
      (set! i (call-leaf bpf_emit base bo i 0x15 36 0 202))        ;; 8: accept
      (set! i (call-leaf bpf_emit base bo i 0x15 35 0 211))        ;; 9: sendmsg
      (set! i (call-leaf bpf_emit base bo i 0x15 34 0 200))        ;; 10: bind
      (set! i (call-leaf bpf_emit base bo i 0x15 33 0 201))        ;; 11: listen
      (set! i (call-leaf bpf_emit base bo i 0x15 32 0 242))       ;; 12: accept4
      (set! i (call-leaf bpf_emit base bo i 0x15 31 0 243))       ;; 13: recvmmsg
      (set! i (call-leaf bpf_emit base bo i 0x15 30 0 269))       ;; 14: sendmmsg
      (set! i (call-leaf bpf_emit base bo i 0x15 29 0 425))       ;; 15: io_uring_setup
      (set! i (call-leaf bpf_emit base bo i 0x15 28 0 426))       ;; 16: io_uring_enter
      (set! i (call-leaf bpf_emit base bo i 0x15 27 0 427))       ;; 17: io_uring_register
      (set! i (call-leaf bpf_emit base bo i 0x15 26 0 438))       ;; 18: pidfd_getfd
      ;; 19: socketpair(199) -> chk_sp(22); 20: sendto(206) -> chk_st(36); 21: allow
      (set! i (call-leaf bpf_emit base bo i 0x15 2 0 199))         ;; 19: -> 22
      (set! i (call-leaf bpf_emit base bo i 0x15 15 0 206))        ;; 20: -> 36
      (set! i (call-leaf bpf_emit base bo i 0x06 0 0 0x7fff0000)) ;; 21: allow
      ;; chk_sp (22..35): full 64-bit domain==1, (type & ~0x80800)==1, proto==0
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 16))         ;; 22: ld arg0_lo
      (set! i (call-leaf bpf_emit base bo i 0x15 0 21 1))         ;; 23: !=1 -> 45
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 20))         ;; 24: ld arg0_hi
      (set! i (call-leaf bpf_emit base bo i 0x15 0 19 0))         ;; 25: !=0 -> 45
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 24))         ;; 26: ld arg1_lo
      (set! i (call-leaf bpf_emit base bo i 0x54 0 0 0xfff7f7ff)) ;; 27: and mask
      (set! i (call-leaf bpf_emit base bo i 0x15 0 16 1))         ;; 28: !=1 -> 45
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 28))         ;; 29: ld arg1_hi
      (set! i (call-leaf bpf_emit base bo i 0x15 0 14 0))         ;; 30: !=0 -> 45
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 32))         ;; 31: ld arg2_lo
      (set! i (call-leaf bpf_emit base bo i 0x15 0 12 0))         ;; 32: !=0 -> 45
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 36))         ;; 33: ld arg2_hi
      (set! i (call-leaf bpf_emit base bo i 0x15 0 10 0))         ;; 34: !=0 -> 45
      (set! i (call-leaf bpf_emit base bo i 0x06 0 0 0x7fff0000)) ;; 35: allow
      ;; chk_st (36..44): full 64-bit dest_addr(arg4)==0 and addrlen(arg5)==0
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 48))         ;; 36: ld arg4_lo
      (set! i (call-leaf bpf_emit base bo i 0x15 0 7 0))          ;; 37: !=0 -> 45
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 52))         ;; 38: ld arg4_hi
      (set! i (call-leaf bpf_emit base bo i 0x15 0 5 0))          ;; 39: !=0 -> 45
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 56))         ;; 40: ld arg5_lo
      (set! i (call-leaf bpf_emit base bo i 0x15 0 3 0))          ;; 41: !=0 -> 45
      (set! i (call-leaf bpf_emit base bo i 0x20 0 0 60))         ;; 42: ld arg5_hi
      (set! i (call-leaf bpf_emit base bo i 0x15 0 1 0))          ;; 43: !=0 -> 45
      (set! i (call-leaf bpf_emit base bo i 0x06 0 0 0x7fff0000)) ;; 44: allow
      ;; 45: deny EPERM
      (set! i (call-leaf bpf_emit base bo i 0x06 0 0 0x00050001)) ;; 45
      ;; 46: allow
      (set! i (call-leaf bpf_emit base bo i 0x06 0 0 0x7fff0000)) ;; 46
      (call-leaf wr_u16 base 312960 i)
      (call-leaf wr_u16 base 312962 0)
      (call-leaf wr_u32 base 312964 0)
      (call-leaf wr_u64 base 312968 (+ base bo))
      (return (linux-syscall 167 22 2 (+ base 312960) 0 0)))))

;; Write decimal non-negative integer v followed by LF to stdout.
(def- print_u64 ((base i64) (v i64)) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p (+ base 312000))
    (let* ((pos i64 31) (x i64 v))
      (ptr-put-u8! p pos 10)
      (set! pos (- pos 1))
      (if (= x 0)
        (progn (ptr-put-u8! p pos 48) (set! pos (- pos 1)))
        (while (> x 0)
          (ptr-put-u8! p pos (+ 48 (mod x 10)))
          (set! x (/ x 10))
          (set! pos (- pos 1))))
      (let* ((start i64 (+ pos 1)))
        (return (linux-syscall 64 1 (+ (+ base 312000) start) (- 32 start)))))))

;; Execute probe-landlock subcommand: print Landlock ABI version (0 if unavailable).
(def- cmd_probe_landlock ((base i64)) -> i64
  (let* ((abi i64 (linux-syscall 444 0 0 1)))
    (call-leaf print_u64 base (if (> abi 0) abi 0))
    (return 0)))

;; Execute probe-afunix subcommand: verify seccomp-afunix denies AF_UNIX socket(), AF_VSOCK,
;; non-stream AF_UNIX socketpair(), io_uring & pidfd_getfd while allowing local socketpair(AF_UNIX, SOCK_STREAM).
(def- cmd_probe_afunix ((base i64)) -> i64
  (if (!= (call-leaf install_seccomp_afunix base) 0) (return 1))
  (if (!= (linux-syscall 198 1 1 0) -1) (return 2))
  (if (!= (linux-syscall 198 40 1 0) -1) (return 3))
  (if (!= (linux-syscall 199 1 2 0 (+ base 312200)) -1) (return 4))
  (if (!= (linux-syscall 199 1 1 0 (+ base 312200)) 0) (return 7))
  (let* ((_c0 i64 (linux-syscall 57 (call-leaf rd_u32 base 312200)))
        (_c1 i64 (linux-syscall 57 (call-leaf rd_u32 base 312204))))
    (if (!= (linux-syscall 425 1 0) -1) (return 5))
    (if (!= (linux-syscall 438 0 0 0) -1) (return 6))
    (return 0)))

;; Execute probe-allnet subcommand: verify seccomp-allnet allows anonymous AF_UNIX SOCK_STREAM socketpair only.
(def- cmd_probe_allnet ((base i64)) -> i64
  (if (!= (call-leaf install_seccomp_allnet base) 0) (return 1))
  (if (!= (linux-syscall 198 2 1 0) -1) (return 2))
  (if (!= (linux-syscall 198 10 1 0) -1) (return 13))
  (if (!= (linux-syscall 198 1 1 0) -1) (return 3))
  (if (!= (linux-syscall 198 40 1 0) -1) (return 14))
  (if (!= (linux-syscall 199 1 2 0 (+ base 312200)) -1) (return 15))
  (if (!= (linux-syscall 199 1 1 0 (+ base 312200)) 0) (return 4))
  (let* ((sv0 i64 (call-leaf rd_u32 base 312200))
        (sv1 i64 (call-leaf rd_u32 base 312204))
        (sock_p i64 (call-leaf cp_lit base 312300 s_probe_sock)))
    (call-leaf wr_u32 base 312216 107)
    (if (!= (linux-syscall 206 sv0 (+ base 312216) 1 0 0 0) 1) (return 5))
    (if (!= (linux-syscall 207 sv1 (+ base 312224) 1 0 0 0) 1) (return 6))
    (if (!= (call-leaf rd_u16 base 312224) 107) (return 7))
    ;; sockaddr_un: AF_UNIX(1) + path
    (call-leaf wr_u16 base 312240 1)
    (call-leaf cp_lit base 312242 s_probe_sock)
    (if (!= (linux-syscall 206 sv0 (+ base 312216) 1 0 (+ base 312240) 16) -1) (return 8))
    ;; msghdr with 1 iovec
    (call-leaf wr_u64 base 312400 (+ base 312216))
    (call-leaf wr_u64 base 312408 1)
    (call-leaf wr_u64 base 312416 0)
    (call-leaf wr_u64 base 312424 0)
    (call-leaf wr_u64 base 312432 (+ base 312400))
    (call-leaf wr_u64 base 312440 1)
    (call-leaf wr_u64 base 312448 0)
    (call-leaf wr_u64 base 312456 0)
    (call-leaf wr_u64 base 312464 0)
    (if (!= (linux-syscall 211 sv0 (+ base 312416) 0) -1) (return 9))
    (let* ((_c0 i64 (linux-syscall 57 sv0))
          (_c1 i64 (linux-syscall 57 sv1)))
      (if (!= (linux-syscall 425 1 0) -1) (return 10))
      (if (!= (linux-syscall 438 0 0 0) -1) (return 11))
      (return (if (> sock_p 0) 0 12)))))

;; Close all inherited FDs >= 3 via close_range with EBADF-tolerant /proc/self/fd fallback.
(def- close_inherited_fds ((base i64)) -> i64
  (let* ((r i64 (linux-syscall 436 3 0xffffffff 0)))
    (if (= r 0) (return 0))
    (let* ((p_pfd i64 (call-leaf cp_lit base 295000 s_procfd))
          (dfd i64 (linux-syscall 56 -100 p_pfd 0x84000 0)))
      (if (< dfd 0) (return -1))
      (let* ((done i64 0))
        (while (= done 0)
          (let* ((n i64 (linux-syscall 61 dfd (+ base 318000) 8192)))
            (if (< n 0) (progn (let* ((_c i64 (linux-syscall 57 dfd))) (return -1))))
            (if (= n 0)
              (set! done 1)
              (let* ((pos i64 0))
                (while (< pos n)
                  (let* ((reclen i64 (call-leaf rd_u16 base (+ 318000 (+ pos 16))))
                        (name_addr i64 (+ (+ base 318000) (+ pos 19))))
                    (if (<= reclen 0) (progn (let* ((_c i64 (linux-syscall 57 dfd))) (return -1))))
                    (let* ((fnum i64 (call-leaf parse_u64 name_addr)))
                      (if (and (>= fnum 3) (!= fnum dfd))
                        (let* ((cr i64 (linux-syscall 57 fnum)))
                          (if (and (!= cr 0) (!= cr -9))
                            (progn (let* ((_c i64 (linux-syscall 57 dfd))) (return -1)))))))
                    (set! pos (+ pos reclen))))))))
        (let* ((_c i64 (linux-syscall 57 dfd)))
          (return 0))))))

;; Sanitize standard FDs 0, 1, 2 under --sandbox-net deny: replace socket stderr with /dev/null
;; and fail closed on socket stdin/stdout or non-EBADF statx error.
(def- sanitize_std_fds ((base i64)) -> i64
  (let* ((p_emp i64 (call-leaf cp_lit base 295064 s_empty))
        (p_null i64 (call-leaf cp_lit base 295080 s_devnull))
        (fd i64 0))
    (while (< fd 3)
      (let* ((rc i64 (linux-syscall 291 fd p_emp 0x1000 0x7ff (+ base 311296))))
        (if (< rc 0)
          (if (!= rc -9) (return -1))
          (let* ((mode i64 (call-leaf rd_u16 base (+ 311296 28))))
            (if (= (bit-and mode 0xf000) 0xc000)
              (if (= fd 2)
                (let* ((dn i64 (linux-syscall 56 -100 p_null 0x80002 0)))
                  (if (< dn 0) (return -1))
                  (let* ((dr i64 (linux-syscall 24 dn 2 0))
                        (_c i64 (linux-syscall 57 dn)))
                    (if (< dr 0) (return -1))))
                (return -1))))))
      (set! fd (+ fd 1)))
    (return 0)))

;; Add one Landlock PATH_BENEATH rule for an open fd and access bitmask.
(def- ll_add_fd ((base i64) (rfd i64) (fd i64) (acc i64)) -> i64
  (call-leaf wr_u64 base 311600 acc)
  (call-leaf wr_u32 base 311608 fd)
  (return (linux-syscall 445 rfd 1 (+ base 311600) 0)))

;; Add one Landlock rule for path_addr (if allow_missing=1, skip ENOENT/ENOTDIR; else fail closed).
(def- ll_add_path_ex ((base i64) (rfd i64) (path_addr i64) (d_acc i64) (f_acc i64) (allow_missing i64)) -> i64
  (if (= path_addr 0) (return (if (= allow_missing 1) 0 -1)))
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p path_addr)
    (if (= (ptr-load-u8 p 0) 0) (return (if (= allow_missing 1) 0 -1))))
  ;; Open O_PATH|O_CLOEXEC (0x280000).
  (let* ((fd i64 (linux-syscall 56 -100 path_addr 0x280000 0)))
    (if (< fd 0) (return (if (and (= allow_missing 1) (or (= fd -2) (= fd -20))) 0 -1)))
    (let* ((p_emp i64 (call-leaf cp_lit base 295064 s_empty))
           (sr i64 (linux-syscall 291 fd p_emp 0x1000 0x7ff (+ base 311296))))
      (if (< sr 0) (progn (let* ((_c i64 (linux-syscall 57 fd))) (return -1))))
      (let* ((mode i64 (call-leaf rd_u16 base (+ 311296 28)))
             (acc i64 (if (= (bit-and mode 0xf000) 0x4000) d_acc f_acc))
             (ar i64 (call-leaf ll_add_fd base rfd fd acc))
             (_c i64 (linux-syscall 57 fd)))
        (return ar)))))

;; Add one optional Landlock rule for path_addr (skipping missing system paths).
(def- ll_add_path ((base i64) (rfd i64) (path_addr i64) (d_acc i64) (f_acc i64)) -> i64
  (return (call-leaf ll_add_path_ex base rfd path_addr d_acc f_acc 1)))

;; Verify pinned workspace statx (st_dev:st_ino) against "<dev>:<ino>" string at wid_addr.
(def- verify_ws_pin ((base i64) (ws_fd i64) (wid_addr i64)) -> i64
  (let-mv ((p (ptr u8 mut)) (_z i64)) (call-leaf as_u8p wid_addr)
    (if (or (= (ptr-load-u8 p 0) 0) (and (= (ptr-load-u8 p 0) 45) (= (ptr-load-u8 p 1) 0)))
      (return 0))
    (let* ((col i64 0))
      (while (and (< col 64) (!= (ptr-load-u8 p col) 0) (!= (ptr-load-u8 p col) 58))
        (set! col (+ col 1)))
      (if (!= (ptr-load-u8 p col) 58) (return -1))
      (ptr-put-u8! p col 0)
      (let* ((exp_dev i64 (call-leaf parse_u64 wid_addr))
            (exp_ino i64 (call-leaf parse_u64 (+ wid_addr (+ col 1)))))
        (ptr-put-u8! p col 58)
        (if (or (< exp_dev 0) (< exp_ino 0)) (return -1))
        (let* ((p_emp i64 (call-leaf cp_lit base 295064 s_empty))
              (sr i64 (linux-syscall 291 ws_fd p_emp 0x1000 0x7ff (+ base 311296))))
          (if (< sr 0) (return -1))
          (let* ((ino i64 (call-leaf rd_u64 base (+ 311296 32)))
                (dmaj i64 (call-leaf rd_u32 base (+ 311296 136)))
                (dmin i64 (call-leaf rd_u32 base (+ 311296 140)))
                (dev i64 (bit-or (bit-or (bit-and dmin 255) (shl (bit-and dmaj 4095) 8))
                                 (bit-or (shl (bit-and dmin -256) 12) (shl (bit-and dmaj -4096) 32)))))
            (return (if (and (= dev exp_dev) (= ino exp_ino)) 0 -1))))))))

;; Copy C-string src into dst_addr (with NUL) and return bytes written including NUL.
(def- copy_cstr ((dst_addr i64) (src_addr i64) (maxn i64)) -> i64
  (let-mv ((dp (ptr u8 mut)) (_z0 i64)) (call-leaf as_u8p dst_addr)
    (let-mv ((sp (ptr u8 mut)) (_z1 i64)) (call-leaf as_u8p src_addr)
      (let* ((i i64 0))
        (while (and (< i (- maxn 1)) (!= (ptr-load-u8 sp i) 0))
          (ptr-put-u8! dp i (ptr-load-u8 sp i))
          (set! i (+ i 1)))
        (ptr-put-u8! dp i 0)
        (return (+ i 1))))))

;; Build envp pointer table at 3670016 from /proc/self/environ (2 MiB buf at 1572864), failing closed on overflow.
(def- build_envp ((base i64) (tmpdir_addr i64) (home_addr i64)) -> i64
  (let* ((p_env i64 (call-leaf cp_lit base 295100 s_environ))
        (en i64 (call-leaf read_proc_file base p_env 1572864 2097152)))
    (if (< en 0) (return 0))
    (let-mv ((ep (ptr u8 mut)) (_z i64)) (call-leaf as_u8p (+ base 1572864))
      (let* ((i i64 0) (cnt i64 0))
        (while (< i en)
          (if (>= cnt 16380) (return 0))
          (let* ((item i64 (+ (+ base 1572864) i))
                (skip i64 0))
            (if (and (!= tmpdir_addr 0) (= (call-leaf cstr_has_pfx item s_tmpdir_eq) 1)) (set! skip 1))
            (if (and (!= home_addr 0) (= (call-leaf cstr_has_pfx item s_home_eq) 1)) (set! skip 1))
            (if (= skip 0)
              (progn
                (call-leaf wr_u64 base (+ 3670016 (* cnt 8)) item)
                (set! cnt (+ cnt 1))))
            (while (and (< i en) (!= (ptr-load-u8 ep i) 0)) (set! i (+ i 1)))
            (set! i (+ i 1))))
        (let* ((ex_off i64 270336))
          (if (!= tmpdir_addr 0)
            (let* ((tlen i64 (call-leaf cstr_len tmpdir_addr 4000)))
              (if (or (>= tlen 3999) (>= cnt 16380)) (return 0))
              (let* ((dst i64 (call-leaf cp_lit base ex_off s_tmpdir_eq))
                     (w i64 (call-leaf copy_cstr (+ dst (len s_tmpdir_eq)) tmpdir_addr 4000)))
                (call-leaf wr_u64 base (+ 3670016 (* cnt 8)) dst)
                (set! cnt (+ cnt 1))
                (set! ex_off (+ ex_off (+ (len s_tmpdir_eq) w))))))
          (if (!= home_addr 0)
            (let* ((hlen i64 (call-leaf cstr_len home_addr 4000)))
              (if (or (>= hlen 3999) (>= cnt 16380)) (return 0))
              (let* ((dst i64 (call-leaf cp_lit base ex_off s_home_eq))
                     (w i64 (call-leaf copy_cstr (+ dst (len s_home_eq)) home_addr 4000)))
                (call-leaf wr_u64 base (+ 3670016 (* cnt 8)) dst)
                (set! cnt (+ cnt 1)))))
          (call-leaf wr_u64 base (+ 3670016 (* cnt 8)) 0)
          (return (+ base 3670016)))))))

;; Exec /bin/sh -c <cmd> with envp_addr (never returns on success; returns 126 on failure).
(def- exec_sh_cmd ((base i64) (cmd_addr i64) (envp_addr i64)) -> i64
  (let* ((sh_p i64 (call-leaf cp_lit base 295200 s_binsh))
        (dc_p i64 (call-leaf cp_lit base 295220 s_dashc)))
    (call-leaf wr_u64 base 294912 sh_p)
    (call-leaf wr_u64 base 294920 dc_p)
    (call-leaf wr_u64 base 294928 cmd_addr)
    (call-leaf wr_u64 base 294936 0)
    (let* ((_er i64 (linux-syscall 221 sh_p (+ base 294912) envp_addr)))
      (return 126))))

;; Add default Linux system RO/RW Landlock rules (/bin, /usr, /etc, /dev/{null,zero,u?random}).
(def- ll_add_sys_defaults ((base i64) (rfd i64) (d_ro i64) (f_ro i64) (d_rw i64) (f_rw i64)) -> i64
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295300 s_ro0) d_ro f_ro) 0) (return -1))
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295320 s_ro1) d_ro f_ro) 0) (return -1))
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295340 s_ro2) d_ro f_ro) 0) (return -1))
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295360 s_ro3) d_ro f_ro) 0) (return -1))
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295380 s_ro4) d_ro f_ro) 0) (return -1))
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295400 s_ro5) d_ro f_ro) 0) (return -1))
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295420 s_ro6) d_ro f_ro) 0) (return -1))
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295440 s_ro7) d_ro f_ro) 0) (return -1))
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295464 s_ro8) d_ro f_ro) 0) (return -1))
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295488 s_rw0) d_ro f_rw) 0) (return -1))
  (if (!= (call-leaf ll_add_path base rfd (call-leaf cp_lit base 295512 s_rw1) d_ro f_rw) 0) (return -1))
  (return 0))

;; Execute exec-landlock subcommand: FD cleanup + Landlock ABI v3-v6 + optional seccomp-allnet + execve.
(def- cmd_exec_landlock ((base i64) (argc i64)) -> i64
  (if (< argc 9) (return 126))
  (let* ((net_allow i64 (call-leaf parse_u64 (call-leaf rd_u64 base (+ 131072 16))))
        (ws_addr i64 (call-leaf rd_u64 base (+ 131072 24)))
        (wid_addr i64 (call-leaf rd_u64 base (+ 131072 32)))
        (ptmp_addr i64 (call-leaf rd_u64 base (+ 131072 40)))
        (nro i64 (call-leaf parse_u64 (call-leaf rd_u64 base (+ 131072 48))))
        (nrw i64 (call-leaf parse_u64 (call-leaf rd_u64 base (+ 131072 56)))))
    (if (or (< net_allow 0) (> net_allow 1) (< nro 0) (< nrw 0)) (return 126))
    (if (!= argc (+ (+ 8 nro) (+ nrw 1))) (return 126))
    (let* ((envp i64 (call-leaf build_envp base ptmp_addr ws_addr)))
      (if (= envp 0) (return 126))
      (if (!= (call-leaf close_inherited_fds base) 0) (return 126))
      (if (and (= net_allow 0) (!= (call-leaf sanitize_std_fds base) 0)) (return 126))
      (let* ((abi i64 (linux-syscall 444 0 0 1)))
        (if (< abi 3) (return 126))
        (if (!= (linux-syscall 167 38 1 0 0 0) 0) (return 126))
        ;; O_RDONLY|O_DIRECTORY(0x4000)|O_NOFOLLOW(0x8000)|O_CLOEXEC(0x80000) = 0x8c000
        (let* ((ws_fd i64 (linux-syscall 56 -100 ws_addr 0x8c000 0)))
          (if (< ws_fd 0) (return 126))
          (if (!= (call-leaf verify_ws_pin base ws_fd wid_addr) 0) (return 126))
          (let* ((f_ro i64 5)
                (d_ro i64 13)
                (f_rw i64 16391)
                (d_rw i64 32767)
                (sc_mask i64 (if (= net_allow 1) 2 3))
                (alen i64 (if (>= abi 6) 24 8)))
            (call-leaf wr_u64 base 311552 d_rw)
            (call-leaf wr_u64 base 311560 0)
            (call-leaf wr_u64 base 311568 sc_mask)
            (let* ((rfd i64 (linux-syscall 444 (+ base 311552) alen 0)))
              (if (< rfd 0) (return 126))
              (if (!= (call-leaf ll_add_sys_defaults base rfd d_ro f_ro d_rw f_rw) 0) (return 126))
              (let* ((j i64 0))
                (while (< j nro)
                  (let* ((pa i64 (call-leaf rd_u64 base (+ 131072 (* (+ 8 j) 8)))))
                    (if (!= (call-leaf ll_add_path_ex base rfd pa d_ro f_ro 0) 0) (return 126)))
                  (set! j (+ j 1))))
              (if (!= (call-leaf ll_add_fd base rfd ws_fd d_rw) 0) (return 126))
              (if (!= (call-leaf ll_add_path base rfd ptmp_addr d_rw f_rw) 0) (return 126))
              (let* ((k i64 0))
                (while (< k nrw)
                  (let* ((pa i64 (call-leaf rd_u64 base (+ 131072 (* (+ (+ 8 nro) k) 8)))))
                    (if (!= (call-leaf ll_add_path base rfd pa d_rw f_rw) 0) (return 126)))
                  (set! k (+ k 1))))
              (if (!= (linux-syscall 446 rfd 0) 0) (return 126))
              (let* ((_cr i64 (linux-syscall 57 rfd)))
                (if (and (= net_allow 0) (!= (call-leaf install_seccomp_allnet base) 0)) (return 126))
                (if (!= (linux-syscall 50 ws_fd) 0) (return 126))
                (let* ((_cw i64 (linux-syscall 57 ws_fd))
                      (cmd_addr i64 (call-leaf rd_u64 base (+ 131072 (* (+ 8 (+ nro nrw)) 8)))))
                  (return (call-leaf exec_sh_cmd base cmd_addr envp)))))))))))

;; Main ELF entry point for alien-sandbox (AArch64 Linux, 4 MiB scratch slab).
(def sbx_entry () -> i64
  (let* ((base i64 (linux-syscall 222 0 4194304 3 34 -1 0)))
    (if (u>= base -4095) (return (linux-syscall 94 126)))
    (let* ((p_cmd i64 (call-leaf cp_lit base 295000 s_cmdline))
           (cn i64 (call-leaf read_proc_file base p_cmd 524288 1048576)))
      (if (<= cn 0) (return (linux-syscall 94 126)))
      (let* ((argc i64 (call-leaf split_nul_ptrs base 524288 cn 131072 2040)))
        (if (< argc 2) (return (linux-syscall 94 126)))
        (let* ((sub_addr i64 (call-leaf rd_u64 base (+ 131072 8)))
               (rc i64 126))
          (cond
            ((= (call-leaf cstr_eq_lit sub_addr s_p_ll) 1)
             (set! rc (call-leaf cmd_probe_landlock base)))
            ((= (call-leaf cstr_eq_lit sub_addr s_p_afu) 1)
             (set! rc (call-leaf cmd_probe_afunix base)))
            ((= (call-leaf cstr_eq_lit sub_addr s_p_net) 1)
             (set! rc (call-leaf cmd_probe_allnet base)))
            ((= (call-leaf cstr_eq_lit sub_addr s_e_afu) 1)
             (if (= argc 3)
               (let* ((envp i64 (call-leaf build_envp base 0 0))
                     (cmd_a i64 (call-leaf rd_u64 base (+ 131072 16))))
                 (if (and (!= envp 0) (= (call-leaf install_seccomp_afunix base) 0))
                   (set! rc (call-leaf exec_sh_cmd base cmd_a envp))))))
            (t
             (if (= (call-leaf cstr_eq_lit sub_addr s_e_ll) 1)
               (set! rc (call-leaf cmd_exec_landlock base argc)))))
          (return (linux-syscall 94 rc)))))))
