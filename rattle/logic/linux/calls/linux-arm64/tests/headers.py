#!/usr/bin/env python3
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0
"""headers.py ANTT [COMPILER...], in the laid out logic/linux/calls: compares the table for arm64 with Linux's headers.

AnTT evaluates the table, and a C compiler for arm64, `cc` if none is given, then has to agree on the number of each call,
on the size of each struct, on the number of each command and option, and on the flags that the table's tests name.
It shows nothing about what a call does. Each size that the table has needs a struct below, so that none goes unread."""
import os, re, subprocess, sys, tempfile

antt, compiler = os.path.abspath(sys.argv[1]), sys.argv[2:] or ["cc"]

def evaluated(file, name):
    run = subprocess.run([antt, "nf", "--whole", file, name], capture_output=True, text=True)
    if run.returncode: sys.exit(run.stdout + run.stderr)
    return " ".join(run.stdout.split())

# The struct behind each size of a row's parameters, in their order. `None` is a plain number, or bytes of no struct.
STRUCTS = {
    "openat2": ["struct open_how"], "sendfile": [None], "copy_file_range": [None, None], "splice": [None, None],
    "fstat": ["struct stat"], "newfstatat": ["struct stat"], "statx": ["struct statx"],
    "statfs": ["struct statfs"], "fstatfs": ["struct statfs"], "cachestat": ["struct cachestat_range", "struct cachestat"],
    "epoll_ctl": ["struct epoll_event"], "epoll_pwait": ["struct epoll_event"],
    "epoll_pwait2": ["struct epoll_event", "struct __kernel_timespec"],
    "getrusage": ["struct rusage"], "times": ["struct tms"], "uname": ["struct new_utsname"],
    "semctl_stat": ["struct semid64_ds"], "msgctl_stat": ["struct msqid64_ds"],
    "adjtimex": ["struct __kernel_timex"], "clock_adjtime": ["struct __kernel_timex"],
    "mq_open": ["struct mq_attr"], "mq_getsetattr": ["struct mq_attr", "struct mq_attr"],
    "nanosleep": ["struct __kernel_timespec"] * 2, "clock_nanosleep": ["struct __kernel_timespec"] * 2,
    "clock_gettime": ["struct __kernel_timespec"], "clock_getres": ["struct __kernel_timespec"],
    "clock_settime": ["struct __kernel_timespec"], "ppoll": ["struct __kernel_timespec"],
    "timerfd_gettime": ["struct __kernel_itimerspec"], "timerfd_settime": ["struct __kernel_itimerspec"] * 2,
    "landlock_add_rule_path_beneath": ["struct landlock_path_beneath_attr"],
    "landlock_add_rule_net_port": ["struct landlock_net_port_attr"],
    "ioctl_tcgets": ["struct termios"], "ioctl_tiocgwinsz": ["struct winsize"],
    "quotactl_get_user": ["struct if_dqblk"], "quotactl_fd_get_user": ["struct if_dqblk"],
    "prlimit64": ["struct rlimit64", "struct rlimit64"], "sched_getparam": ["int"],
    "utimensat": ["struct __kernel_timespec[2]"], "gettimeofday": ["struct __kernel_old_timeval"],
    "settimeofday": ["struct __kernel_old_timeval"], "sched_rr_get_interval": ["struct __kernel_timespec"],
    "semtimedop": ["struct __kernel_timespec"], "mq_timedsend": ["struct __kernel_timespec"],
    "mq_timedreceive": [None, None, "struct __kernel_timespec"], "pselect6": ["struct __kernel_timespec"],
    "capget": [None, "struct __user_cap_data_struct[2]"], "capset": [None, "struct __user_cap_data_struct[2]"],
    # These have the 128 bytes that the table gives a request, whose first word says how many of them Linux reads.
    "statmount": [None], "listmount": [None],
}
STRUCTS |= {f"fcntl_{lock}": ["struct flock"] for lock in ["getlk", "setlk", "setlkw", "ofd_getlk", "ofd_setlk", "ofd_setlkw"]}

OPTIONS = {"ip": ("IPPROTO_IP", "IP_"), "ipv6": ("IPPROTO_IPV6", "IPV6_")}
TCP = ["nodelay", "keepidle", "keepintvl", "keepcnt", "quickack", "user_timeout", "rto_max_ms", "rto_min_us", "tcp_info"]
COMMANDS = {
    "close_range_cloexec": ["CLOSE_RANGE_CLOEXEC"], "rt_sigprocmask_block": ["SIG_BLOCK"], "signalfd4": ["0xffffffffu"],
    "kcmp_file": ["KCMP_FILE"], "syslog_read_all": ["3"], "syslog_size_buffer": ["10"],
    "landlock_add_rule_path_beneath": ["LANDLOCK_RULE_PATH_BENEATH"], "landlock_add_rule_net_port": ["LANDLOCK_RULE_NET_PORT"],
    "quotactl_get_user": ["QCMD(Q_GETQUOTA, USRQUOTA)"], "quotactl_fd_get_user": ["QCMD(Q_GETQUOTA, USRQUOTA)"],
    "keyctl_get_keyring_id": ["KEYCTL_GET_KEYRING_ID"], "keyctl_read": ["KEYCTL_READ"],
    "semctl_rmid": ["IPC_RMID"], "semctl_stat": ["IPC_STAT"], "semctl_getval": ["GETVAL"], "semctl_setval": ["SETVAL"],
    "msgctl_rmid": ["IPC_RMID"], "msgctl_stat": ["IPC_STAT"],
}

def command(name):
    if name in COMMANDS: return COMMANDS[name]
    if name.startswith(("getsockopt_", "setsockopt_")):
        option = name[11:]
        if option in TCP: return ["IPPROTO_TCP", "TCP_" + option.removeprefix("tcp_").upper()]
        for family, (level, prefix) in OPTIONS.items():
            if option.startswith(family + "_"): return [level, prefix + option[len(family) + 1:].upper()]
        return ["SOL_SOCKET", "SO_" + option.upper()]
    kind, rest = name.split("_", 1)
    return [{"fcntl": "F_", "epoll": "EPOLL_", "prctl": "PR_", "ioctl": ""}[kind] + rest.upper()]

checks, seen, unread = [], 0, []
def check(name, fact): checks.append(f'_Static_assert({fact}, "{name}: {fact}");')

rows = re.split(r"record \{\s*name\s*=\s*", evaluated("src/Row.antt", "derived_rows"))[1:]
for row in rows:
    name = re.match(r'"(\w+)"', row)[1]
    call = re.search(r"call = (?:\w+\.)*(\w+)", row)[1].rstrip("_")
    check(name, f"__NR_{call} == {re.search(r'number = (\d+)', row)[1]}")
    sizes = [int(n) for n in re.findall(r"\b(?:inStruct|outStruct|outEvenOnError|outCounted \d+|outPartial|fixed) (\d+)", row)]
    structs = STRUCTS.get(name) or STRUCTS.get(call) or []
    for at, size in enumerate(sizes):
        struct = structs[at] if at < len(structs) else None
        if struct: check(name, f"sizeof({struct}) == {size}")
        elif size > 8 and at >= len(structs): unread.append(f"{name}: {size}")
    seen += 1

for name, numbers in re.findall(r'\("(\w+)", \d+, ([^()]*?)\)', evaluated("src/Row.antt", "derived_commands")):
    numbers = re.findall(r"\d+", numbers)
    wanted = command(name)
    if len(wanted) != len(numbers): sys.exit(f"{name} has {numbers}, and {wanted} are given here")
    for number, constant in zip(numbers, wanted): check(name, f"(unsigned)({constant}) == {number}u")

# What SystemCalls.antt's tests of flags name.
for fact in ["O_NOCTTY == 0x100", "FASYNC == 0x2000", "O_DIRECT == 0x10000", "O_CREAT == 0x40", "__O_TMPFILE == 0x400000",
             "O_PATH == 0x200000", "(O_CLOEXEC | O_NOFOLLOW | O_DIRECTORY | O_PATH) == 0x28c000", "sizeof(struct pollfd) == 8",
             "RLIMIT_STACK == 3", "sizeof(struct iovec) == 16", "sizeof(struct new_utsname) == 390",
             "sizeof(__kernel_fd_set) == 128", "sizeof(struct xattr_args) == 16"]: check("flags", fact)
check("exit_group", "__NR_exit_group == " + re.search(r"Sysno\.exit_group = (\d+)", open("src/Numbers.antt").read())[1])
# What std reads of a file's status.
for field, at, size in [("st_dev", 0, 8), ("st_ino", 8, 8), ("st_mode", 16, 4), ("st_nlink", 20, 4), ("st_uid", 24, 4),
                        ("st_gid", 28, 4), ("st_rdev", 32, 8), ("st_size", 48, 8), ("st_blksize", 56, 4), ("st_blocks", 64, 8),
                        ("st_atime", 72, 8), ("st_atime_nsec", 80, 8), ("st_mtime", 88, 8), ("st_mtime_nsec", 96, 8),
                        ("st_ctime", 104, 8), ("st_ctime_nsec", 112, 8)]:
    check("fstat", f"__builtin_offsetof(struct stat, {field}) == {at} && sizeof(((struct stat *)0)->{field}) == {size}")
if seen < 250 or len(checks) < 400: sys.exit(f"read only {seen} rows and {len(checks)} facts")

headers = """linux/types asm/unistd asm/stat asm/statfs asm/fcntl linux/stat linux/openat2 linux/eventpoll linux/sem linux/msg linux/resource
 linux/timex linux/times linux/time linux/time_types linux/utsname linux/mqueue linux/poll linux/uio linux/landlock linux/termios asm/ioctls
 linux/fs linux/quota linux/kcmp linux/keyctl linux/prctl linux/close_range linux/mman asm/socket linux/in linux/in6 linux/tcp linux/xattr
 linux/posix_types asm/signal linux/fcntl linux/capability""".split()
source = "#ifndef __aarch64__\n#error this compiler isn't for arm64\n#endif\n" + "".join(f"#include <{h}.h>\n" for h in headers)
with tempfile.TemporaryDirectory() as folder:
    file = f"{folder}/check.c"
    open(file, "w").write(source + "\n".join(checks) + "\n")
    run = subprocess.run([*compiler, "-w", "-fsyntax-only", file], capture_output=True, text=True)
wrong = [line for line in run.stderr.splitlines() if "error:" in line]
for line in wrong + [f"no struct is given for {it}" for it in unread]: print(line)
print(f"{seen} calls, {len(checks)} facts, {len(wrong)} wrong, {len(unread)} sizes unread")
sys.exit(bool(wrong or unread or run.returncode))
