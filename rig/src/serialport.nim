## A serial port that never blocks the server.
import std/[asyncdispatch, monotimes, os, posix, strutils, termios, times]

type SerialPort* = object
  fd: cint

var
  TIOCMGET {.importc, header: "<sys/ioctl.h>".}: culong
  TIOCMSET {.importc, header: "<sys/ioctl.h>".}: culong
  TIOCM_DTR {.importc, header: "<sys/ioctl.h>".}: cint
  TIOCM_RTS {.importc, header: "<sys/ioctl.h>".}: cint
  CRTSCTS {.importc, header: "<termios.h>".}: Cflag
proc ioctl(fd: cint; req: culong; arg: ptr cint): cint {.importc, header: "<sys/ioctl.h>".}

proc openSerial*(path: string): SerialPort =
  ## 115200 baud, 8N1, raw.
  result.fd = posix.open(path.cstring, O_RDWR or O_NOCTTY or O_NONBLOCK or O_CLOEXEC)
  if result.fd < 0: raiseOSError(osLastError(), path)
  var t: Termios
  if tcGetAttr(result.fd, t.addr) != 0:
    let e = osLastError()
    discard posix.close(result.fd)
    raiseOSError(e, path & " is not a serial port")
  t.c_iflag = 0
  t.c_oflag = 0
  t.c_lflag = 0
  t.c_cflag = (t.c_cflag and not (CSIZE or PARENB or CSTOPB or CRTSCTS)) or CS8 or CREAD or CLOCAL
  discard cfSetIspeed(t.addr, B115200)
  discard cfSetOspeed(t.addr, B115200)
  discard tcSetAttr(result.fd, TCSANOW, t.addr)

proc close*(p: SerialPort) = discard posix.close(p.fd)

proc setLines(p: SerialPort; dtr, rts: bool) =
  var v: cint
  if ioctl(p.fd, TIOCMGET, v.addr) != 0: raiseOSError(osLastError(), "reset lines")
  v = v and not (TIOCM_DTR or TIOCM_RTS)
  if dtr: v = v or TIOCM_DTR
  if rts: v = v or TIOCM_RTS
  if ioctl(p.fd, TIOCMSET, v.addr) != 0: raiseOSError(osLastError(), "reset lines")

proc reset*(p: SerialPort) {.async.} =
  ## The usual two-transistor circuit: RTS holds the chip in reset, DTR off
  ## lets it start its program rather than the boot loader.
  p.setLines(dtr = false, rts = true)
  await sleepAsync(100)
  p.setLines(dtr = false, rts = false)

proc send*(p: SerialPort; text: string) {.async.} =
  var at = 0
  while at < text.len:
    let n = posix.write(p.fd, text[at].unsafeAddr, text.len - at)
    if n > 0: at += n
    elif errno == EAGAIN: await sleepAsync(5)
    elif errno != EINTR: raiseOSError(osLastError(), "serial write")

proc read*(p: SerialPort; seconds: float; until: string; limit: int): Future[string] {.async.} =
  ## Stops at the time limit, the size limit, or once `until` has arrived.
  let start = getMonoTime()
  var buf: array[4096, char]
  while (getMonoTime() - start).inMilliseconds.float < seconds * 1000 and result.len < limit:
    let n = posix.read(p.fd, buf[0].addr, buf.len)
    if n > 0:
      let from0 = max(0, result.len - until.len)
      for i in 0 ..< min(n, limit - result.len): result.add buf[i]
      if until.len > 0 and result.find(until, from0) >= 0: return
    elif n < 0 and errno notin [EAGAIN, EINTR]:
      raiseOSError(osLastError(), "serial read (was the board unplugged?)")
    else: await sleepAsync(5)
