# The same language in Nim, small enough to compare how it reads and what it catches.
type
  Signal* = ref object
    op: string
    args: seq[Signal]
    value: float
  Light* = object
    r, g, b, cover: Signal
  Point* = object
    u*, v*: Signal
  Place* = object
    left*, deep*, height*: Signal
  Picture* = proc (at: Point): Light {.noSideEffect.}
  Layer* = proc (at: Place): Light {.noSideEffect.}
  Pattern* = object
    hits, steps: int

converter lit*(x: float): Signal = Signal(op: "lit", value: x)
converter lit*(x: int): Signal = Signal(op: "lit", value: x.float)
func node(op: string, args: varargs[Signal]): Signal = Signal(op: op, args: @args)
func `+`*(a, b: Signal): Signal = node("+", a, b)
func `-`*(a, b: Signal): Signal = node("-", a, b)
func `*`*(a, b: Signal): Signal = node("*", a, b)
func `/`*(a, b: Signal): Signal = node("/", a, b)
func wave*(a: Signal): Signal = node("wave", a)
func root*(a: Signal): Signal = node("root", a)
let time* = node("now")
func rgb*(r, g, b: Signal): Light = Light(r: r, g: g, b: b, cover: lit(1.0))
func grey*(a: Signal): Light = rgb(a, a, a)
func euclid*(k, n: int): Pattern = Pattern(hits: k, steps: n)

func spin*(p: Picture, turns: Signal): Picture =
  result = func (at: Point): Light =
    let (s, c) = (wave(turns), wave(turns + 0.25))
    p(Point(u: at.u * c - at.v * s, v: at.u * s + at.v * c))
func trail*(p: Picture, keep: Signal): Picture =
  result = func (at: Point): Light = p(at)            # stands in for the real one
func fromAbove*(p: Picture): Layer =
  result = func (at: Place): Light = p(Point(u: at.left, v: at.deep))
func fromSide*(p: Picture): Layer =
  result = func (at: Place): Light = p(Point(u: at.left, v: at.height))
func over*(a, b: Layer): Layer =
  result = func (at: Place): Light =
    discard b(at)
    a(at)
func hook*[T](thing: T, knob: Signal, f: proc (s: Signal): Signal): T = thing
let speed* = node("knob")
func dot*(at: Point): Light = grey(1.0 - root(at.u * at.u + at.v * at.v))
func fire*(at: Point): Light = grey(at.v)
