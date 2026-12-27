## Nim 2.4.4's JavaScript copies even a three-number object by walking its type.
## This gives flat objects a short way through. build.nims runs it.
import re, sys
s = open(sys.argv[1]).read()
new = '''function nimCopy(d, s, t) {
  var k = t.flat;
  if (k === undefined) {
    k = null;
    var n = t.node, l = n && (n.kind === 2 ? n.sons : n.kind === 1 ? [n] : null);
    if ((t.kind === 17 || t.kind === 18) && !t.base && l && l.every(function (x) { return x.kind === 1 && !x.typ.node && typeof s[x.offset] === "number"; }))
      k = l.map(function (x) { return x.offset; });
    t.flat = k;
  }
  if (k === null) return nimCopySlow(d, s, t);
  if (d === null || d === undefined) d = {};
  for (var i = 0; i < k.length; i++) d[k[i]] = s[k[i]];
  return d;
}
'''
assert s.count('function nimCopy(') == 1
s = s.replace('function nimCopy(', new + 'function nimCopySlow(')
open(sys.argv[1], 'w').write(s)
