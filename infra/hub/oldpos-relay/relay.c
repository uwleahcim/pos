/*
 * RELAY.C   Sends the old POS's orders down a serial cable to the new POS's hub.
 *
 * It runs on a DOS PC that is logged into the old POS's shared folder, reads the day's order file
 * (named by the date, 042326) and sends every order that is new or changed out of a COM port. It
 * never writes to the file, and it is built to stay out of the old POS's way (docs/old-pos-orders.md).
 *
 * What the old POS does, read out of its own programs (WellGin V3.1, DEAL.EXE): it opens the file for
 * each thing it does and closes it again. A new order's number is taken with the file open shared; an
 * order is saved with the file open for itself alone, and that opening is tried over and over until
 * it succeeds. So while anything else has the file open, a terminal that saves waits, for exactly as
 * long as the file is held. A copy of the whole file holds it for the whole copy. This holds it for
 * the reading of an order or two:
 *
 *   - It looks at the folder's listing (size and time of the file) a few times a second. That does not
 *     open the file. It reads only after the POS has written, and on a slow sweep in between.
 *   - When it reads, it opens the file read-only and shared (deny none), reads one or two orders, and
 *     closes it: the file is open for milliseconds, as it is when another terminal saves. It never
 *     reads the whole file in one go, and nothing is sent down the cable while the file is open.
 *   - If the file cannot be opened, the POS has it: it waits a second and tries again. It never insists.
 *   - It opens no other file of the POS's. (\WELL\PICTURE.MAS is the POS's own lock.)
 *   - It loads no driver and hooks no interrupt. The COM port is polled.
 *
 * The cable: 8 data bits, no parity, 1 stop bit, no flow control (a null-modem cable; three wires are
 * enough: TX, RX, ground).
 *
 *   to the hub:   A5 5A  type  seq  record(2)  length(2)  bytes...  crc(2)
 *                 type 'R': one order, its head (512 bytes) and the dishes in use (36 bytes each).
 *                 type 'H': hello: file name(6) records(2) settled(1) held(2) digest(2) version(1) busy(2)
 *                           late(2)
 *   from the hub: 06 seq  got it       15 seq  damaged, send again       12 seq  send everything again
 *
 * Numbers are little-endian. The crc is CRC-16/CCITT (0x1021, start 0xFFFF) over type to the last
 * byte. An order is sent again until the hub says it got it, and the hello's digest lets the hub ask
 * for everything again when the two ever disagree.
 *
 * Build (Open Watcom 2):  wcl -bt=dos -ms -0 -os -zq relay.c
 * Run:                    RELAY G:\WELLGIN [COM=1] [BAUD=38400] [PER=2] [GAP=4] [HOT=30] [ALL=300]
 *                               [FILE=042326]
 *                         Esc stops it.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <dos.h>
#include <conio.h>
#include <io.h>
#include <fcntl.h>
#include <share.h>
#include <i86.h>

#define VERSION   2
#define RECORD    2384
#define HEAD      512
#define DISH      36
#define DISHES    52
#define MAXREC    3000          /* orders in a day, at most */
#define PER_MAX   8             /* orders read in one opening of the file, at most */

#define F_HELD    1             /* the hub has this order as it was last read (crcs[]) */
#define F_NEED    2             /* to be read again */
#define F_PAID    4             /* paid on the POS: it changes rarely */
#define F_SWEPT   8             /* to be read for a slow sweep, not because the folder's listing changed */

#define ACK       0x06
#define NAK       0x15
#define RESEND    0x12

#define SECOND    18L           /* BIOS clock ticks */
#define ECHO      46L           /* the folder's time has 2-second steps: look again 2.5 s after a change */

static unsigned char  bufs[PER_MAX][RECORD];
static unsigned       which[PER_MAX];
static unsigned short crcs[MAXREC];
static unsigned char  flags[MAXREC];
static unsigned short crctab[256];

static unsigned       port;
static unsigned char  seq;
static unsigned       records;          /* records in the file, the empty first one counted */
static unsigned       cursor;
static unsigned long  sent, errors, busy, late;
static int            hub_up;

/* --- the clock ------------------------------------------------------------------------------ */

static unsigned long ticks(void)
{
    unsigned long t;
    _disable();
    t = *(unsigned long __far *)MK_FP(0x40, 0x6C);
    _enable();
    return t;
}

/* Ticks since `start`. The BIOS clock starts again at midnight: then everything is due. */
static unsigned long since(unsigned long start)
{
    unsigned long now = ticks();
    return now >= start ? now - start : 0x7FFFFFFFL;
}

/* --- the COM port, polled ---------------------------------------------------------------------- */

static void com_open(unsigned com, long baud)
{
    static unsigned usual[4] = { 0x3F8, 0x2F8, 0x3E8, 0x2E8 };
    unsigned divisor = (unsigned)(115200L / baud);

    port = *(unsigned __far *)MK_FP(0x40, (com - 1) * 2);
    if (port == 0)
        port = usual[com - 1];
    outp(port + 1, 0x00);               /* no interrupts */
    outp(port + 3, 0x80);               /* the divisor */
    outp(port + 0, divisor & 0xFF);
    outp(port + 1, divisor >> 8);
    outp(port + 3, 0x03);               /* 8N1 */
    outp(port + 2, 0x07);               /* a 16550's buffers on and emptied; an 8250 ignores it */
    outp(port + 4, 0x03);               /* DTR and RTS */
    inp(port);
    inp(port + 5);
}

static int tx(unsigned char b)
{
    unsigned long start = ticks();
    while (!(inp(port + 5) & 0x20))
        if (since(start) > SECOND)
            return 0;
    outp(port, b);
    return 1;
}

/* One byte from the hub, or -1 when none comes in `wait` ticks. */
static int rx(unsigned long wait)
{
    unsigned long start = ticks();
    for (;;) {
        if (inp(port + 5) & 0x01)
            return inp(port);
        if (since(start) > wait)
            return -1;
    }
}

static unsigned short crc16(const unsigned char *p, unsigned n, unsigned short crc)
{
    while (n--)
        crc = (unsigned short)((crc << 8) ^ crctab[(crc >> 8) ^ *p++]);
    return crc;
}

static void crc_table(void)
{
    unsigned i, k;
    unsigned short c;
    for (i = 0; i < 256; i++) {
        c = (unsigned short)(i << 8);
        for (k = 0; k < 8; k++)
            c = (unsigned short)((c & 0x8000) ? (c << 1) ^ 0x1021 : c << 1);
        crctab[i] = c;
    }
}

/* Sends one frame and gives the hub's answer: ACK, NAK, RESEND, or 0 when it says nothing. */
static int send_frame(unsigned char type, unsigned record, const unsigned char *p, unsigned n)
{
    unsigned char h[8];
    unsigned short crc;
    unsigned i;
    int b, s;
    unsigned long start;

    h[0] = 0xA5; h[1] = 0x5A; h[2] = type; h[3] = ++seq;
    h[4] = record & 0xFF; h[5] = record >> 8;
    h[6] = n & 0xFF; h[7] = n >> 8;
    crc = crc16(h + 2, 6, 0xFFFF);
    crc = crc16(p, n, crc);

    while (inp(port + 5) & 0x01)        /* what is left of an old answer */
        inp(port);
    for (i = 0; i < 8; i++)
        if (!tx(h[i])) return 0;
    for (i = 0; i < n; i++)
        if (!tx(p[i])) return 0;
    if (!tx(crc & 0xFF) || !tx(crc >> 8)) return 0;

    start = ticks();
    while (since(start) <= 2 * SECOND) {
        b = rx(2);
        if (b != ACK && b != NAK && b != RESEND)
            continue;
        s = rx(4);
        if (s == seq)
            return b;
    }
    return 0;
}

/* --- the orders ------------------------------------------------------------------------------- */

static void forget(void)                /* the hub has nothing: every order is to be read and sent */
{
    unsigned i;
    for (i = 0; i < MAXREC; i++)
        flags[i] = F_NEED;
}

/* The open orders, or all of them, are to be read again: because the POS wrote, or for a slow sweep. */
static void mark(int all, int sweep)
{
    unsigned i;
    for (i = 1; i < records; i++)
        if (all || !(flags[i] & F_PAID) || i + 4 >= records) {
            if (!sweep)
                flags[i] &= ~F_SWEPT;
            else if (!(flags[i] & F_NEED))
                flags[i] |= F_SWEPT;
            flags[i] |= F_NEED;
        }
}

/* The next order to read, going down from where the last reading stopped and round again. */
static unsigned next_needed(void)
{
    unsigned k, i;
    if (records < 2)
        return 0;
    for (k = 0; k < records - 1; k++) {
        if (cursor < 1 || cursor >= records)
            cursor = records - 1;
        i = cursor--;
        if (flags[i] & F_NEED)
            return i;
    }
    return 0;
}

static void send_order(unsigned i, const unsigned char *r)
{
    unsigned count = r[48] | (r[49] << 8);
    unsigned n;
    unsigned short crc;
    int answer, swept;

    if (count > DISHES || r[50] || r[51])
        count = DISHES;                 /* caught half written: all of it, the hub will see */
    n = HEAD + count * DISH;
    crc = crc16(r, n, 0xFFFF);
    swept = flags[i] & F_SWEPT;
    flags[i] &= ~(F_NEED | F_PAID | F_SWEPT);
    if (r[258] == 1)
        flags[i] |= F_PAID;
    if ((flags[i] & F_HELD) && crcs[i] == crc)
        return;
    if (!hub_up) {                      /* nobody is listening: the hello finds the hub again */
        flags[i] |= F_NEED | swept;
        return;
    }
    if (swept && (flags[i] & F_HELD))
        late++;                         /* it had changed, and only a slow sweep found it */
    answer = send_frame('R', i, r, n);
    if (answer == ACK) {
        crcs[i] = crc;
        flags[i] |= F_HELD;
        sent++;
    } else if (answer == RESEND) {
        forget();
    } else {
        flags[i] |= F_NEED;
        errors++;
        if (answer == 0)
            hub_up = 0;
    }
}

static void hello(const char *name)
{
    unsigned char p[18];
    unsigned i, held = 0;
    unsigned short digest = 0;
    int settled = 1, answer;

    for (i = 1; i < records; i++) {
        if (flags[i] & F_HELD) {
            held++;
            digest = (unsigned short)(digest + (crcs[i] ^ (unsigned short)(i * 40503u)));
        } else {
            settled = 0;
        }
    }
    memcpy(p, name, 6);
    p[6] = records & 0xFF; p[7] = records >> 8;
    p[8] = (unsigned char)settled;
    p[9] = held & 0xFF; p[10] = held >> 8;
    p[11] = digest & 0xFF; p[12] = digest >> 8;
    p[13] = VERSION;
    p[14] = (unsigned char)(busy & 0xFF); p[15] = (unsigned char)((busy >> 8) & 0xFF);
    p[16] = (unsigned char)(late & 0xFF); p[17] = (unsigned char)((late >> 8) & 0xFF);
    answer = send_frame('H', 0, p, 18);
    hub_up = (answer == ACK || answer == RESEND);
    if (answer == RESEND)
        forget();
}

/* DOS asks "Abort, Retry, Fail?" when the network drive is gone. Nobody is there to answer: fail. */
static int __far critical(unsigned deverr, unsigned errcode, unsigned __far *devhdr)
{
    deverr = deverr; errcode = errcode; devhdr = devhdr;
    _hardresume(_HARDERR_FAIL);
    return 0;
}

static long option(int argc, char **argv, const char *key, long otherwise)
{
    int i;
    size_t n = strlen(key);
    for (i = 2; i < argc; i++)
        if (strnicmp(argv[i], key, n) == 0 && argv[i][n] == '=')
            return atol(argv[i] + n + 1);
    return otherwise;
}

static const char *option_text(int argc, char **argv, const char *key)
{
    int i;
    size_t n = strlen(key);
    for (i = 2; i < argc; i++)
        if (strnicmp(argv[i], key, n) == 0 && argv[i][n] == '=')
            return argv[i] + n + 1;
    return NULL;
}

/* The file's whole name: the folder, and the day. */
static void join(char *path, const char *folder, const char *name)
{
    size_t len;
    strncpy(path, folder, 80);
    path[80] = 0;
    len = strlen(path);
    if (len && path[len - 1] != '\\' && path[len - 1] != ':')
        strcat(path, "\\");
    strcat(path, name);
}

static int exists(const char *path)     /* by the folder's listing: the file is not opened */
{
    struct find_t found;
    return _dos_findfirst(path, _A_NORMAL | _A_RDONLY | _A_ARCH, &found) == 0;
}

/* The day's file is named by the date, as the POS names it: 042326. After midnight the POS stays on the
 * day it was on until 6 in the morning, so until then yesterday's file is the day's while there is
 * no file for today. */
static void day_name(char *name, const char *folder)
{
    static unsigned char days[12] = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 };
    struct dosdate_t d;
    struct dostime_t t;
    char path[100], before[8];
    unsigned month, day, year;

    _dos_getdate(&d);
    _dos_gettime(&t);
    month = d.month; day = d.day; year = d.year;
    sprintf(name, "%02u%02u%02u", month, day, year % 100);
    if (t.hour >= 6)
        return;
    join(path, folder, name);
    if (exists(path))
        return;
    if (--day == 0) {
        if (--month == 0) {
            month = 12;
            year--;
        }
        day = days[month - 1];
        if (month == 2 && year % 4 == 0)        /* true of every year a PC's clock knows but 2100 */
            day = 29;
    }
    sprintf(before, "%02u%02u%02u", month, day, year % 100);
    join(path, folder, before);
    if (exists(path))
        strcpy(name, before);
}

int main(int argc, char **argv)
{
    char path[100], name[8], was[8];
    const char *fixed;
    struct find_t found;
    unsigned long seen_size = 0xFFFFFFFFL, last_hello, last_hot, last_all, last_shown, echo = 0, wait_until = 0, t0;
    unsigned long hot_every, all_every;
    unsigned seen_time = 0, seen_date = 0, com, per, k, i, n, pending;
    long baud, gap, hot, all;
    int fd, there, got;

    if (argc < 2) {
        printf("RELAY folder [COM=1] [BAUD=38400] [PER=2] [GAP=4] [HOT=30] [ALL=300] [FILE=mmddyy]\n");
        printf("  folder  where the old POS keeps the day's order file, e.g. G:\\WELLGIN\n");
        printf("  PER     orders read each time the file is opened (1 to %d)\n", PER_MAX);
        printf("  GAP     clock ticks (1/18 s) between looks at the folder\n");
        printf("  HOT     seconds between slow sweeps of the open orders, written or not\n");
        printf("  ALL     seconds between slow sweeps of every order\n");
        return 1;
    }
    com = (unsigned)option(argc, argv, "COM", 1);
    baud = option(argc, argv, "BAUD", 38400L);
    per = (unsigned)option(argc, argv, "PER", 2);
    gap = option(argc, argv, "GAP", 4);
    hot = option(argc, argv, "HOT", 30);
    all = option(argc, argv, "ALL", 300);
    fixed = option_text(argc, argv, "FILE");
    if (com < 1 || com > 4 || baud < 300 || baud > 115200L || per < 1 || per > PER_MAX || gap < 1
            || hot < 2 || hot > 3600 || all < hot || all > 3600) {
        printf("RELAY: COM is 1 to 4, BAUD 300 to 115200, PER 1 to %d, GAP 1 or more,\n", PER_MAX);
        printf("       HOT 2 to 3600, ALL from HOT to 3600\n");
        return 1;
    }
    hot_every = (unsigned long)hot * SECOND;
    all_every = (unsigned long)all * SECOND;

    _harderr(critical);
    crc_table();
    com_open(com, baud);
    forget();
    was[0] = 0;
    last_hello = last_hot = last_all = last_shown = ticks();
    printf("RELAY %d: %s to COM%u at %ld baud. Esc stops it.\n", VERSION, argv[1], com, baud);

    for (;;) {
        if (kbhit() && getch() == 27)
            break;

        /* which file: the day's, by the PC's own date */
        if (fixed != NULL) {
            strncpy(name, fixed, 6);
            name[6] = 0;
        } else {
            day_name(name, argv[1]);
        }
        if (strcmp(name, was) != 0) {
            strcpy(was, name);
            records = 0;
            seen_size = 0xFFFFFFFFL;
            forget();
            hello(name);                /* the hub hears which file before any order of it */
            last_hello = ticks();
        }
        join(path, argv[1], name);

        /* the folder's listing: this does not open the file */
        there = _dos_findfirst(path, _A_NORMAL | _A_RDONLY | _A_ARCH, &found) == 0;
        if (there) {
            n = (unsigned)(found.size / RECORD);
            if (n > MAXREC)
                n = MAXREC;
            if (n < records)
                forget();               /* the file is shorter: a new one under the same name */
            records = n;
            if (found.size != seen_size || found.wr_time != seen_time || found.wr_date != seen_date) {
                seen_size = found.size;
                seen_time = found.wr_time;
                seen_date = found.wr_date;
                mark(0, 0);             /* the POS wrote: the open orders are read again */
                echo = ticks();
            }
            if (echo && since(echo) >= ECHO) {
                mark(0, 0);
                echo = 0;
            }
            if (since(last_hot) >= hot_every) {
                mark(0, 1);
                last_hot = ticks();
            }
            if (since(last_all) >= all_every) {
                mark(1, 1);
                last_all = ticks();
            }
        } else {
            records = 0;
        }

        /* read a few orders: open, read, close, and only then talk to the hub */
        if (there && hub_up && (wait_until == 0 || since(wait_until) >= SECOND)) {
            wait_until = 0;
            i = next_needed();
            if (i) {
                fd = sopen(path, O_RDONLY | O_BINARY, SH_DENYNO);
                if (fd == -1) {
                    busy++;             /* the POS has it: give way */
                    flags[i] |= F_NEED;
                    wait_until = ticks();
                } else {
                    k = 0;
                    while (i && k < per) {
                        got = -1;
                        if (lseek(fd, (long)i * RECORD, SEEK_SET) != -1L)
                            got = read(fd, bufs[k], RECORD);
                        if (got != RECORD)
                            break;      /* not all there yet: it stays to be read */
                        flags[i] &= ~F_NEED;
                        which[k++] = i;
                        i = k < per ? next_needed() : 0;
                    }
                    close(fd);
                    for (i = 0; i < k; i++)
                        send_order(which[i], bufs[i]);
                }
            }
        }

        if (since(last_hello) >= 2 * SECOND) {
            hello(name);
            last_hello = ticks();
        }
        if (since(last_shown) >= SECOND / 2) {
            pending = 0;
            for (i = 1; i < records; i++)
                if (!(flags[i] & F_HELD))
                    pending++;
            printf("\r%s %s orders %u to send %u sent %lu hub %s busy %lu late %lu errors %lu  ",
                   name, there ? "" : "(no file yet)", records ? records - 1 : 0, pending, sent,
                   hub_up ? "ok" : "SILENT", busy, late, errors);
            fflush(stdout);
            last_shown = ticks();
        }

        t0 = ticks();
        while (since(t0) < (unsigned long)gap)
            if (kbhit())
                break;
    }
    printf("\nRELAY stopped.\n");
    return 0;
}
