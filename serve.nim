## A bridge, because a web page can't speak UDP. It serves index.html, finds
## WLED controllers, and passes each frame the page sends on to one of them.
##
##   nim build.nims && nim c -d:release -r serve.nim          # this computer only
##   nim build.nims && nim c -d:release -r serve.nim --lan    # phones too
import std/[asyncdispatch, asynchttpserver, json, net, os, strutils, tables, uri]
import packets, wled

let udp = newSocket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
var known: Table[string, string]                   # names already looked up

proc answer(req: Request) {.async, gcsafe.} =
  {.cast(gcsafe).}:                                # one thread, honestly
    let origin = req.headers.getOrDefault("origin").toString
    if origin.len > 0 and origin != "http://" & req.headers.getOrDefault("host").toString:
      await req.respond(Http403, "Not from another site's page")
      return
    try:
      case $req.reqMethod & " " & req.url.path
      of "GET /":
        await req.respond(Http200, readFile(getAppDir() / "index.html"),
                          newHttpHeaders({"Content-Type": "text/html; charset=utf-8"}))
      of "GET /wleds":
        var list = newJArray()
        for (name, address) in findWleds():
          known[name] = address
          list.add %*{"name": name, "address": address}
        await req.respond(Http200, $list, newHttpHeaders({"Content-Type": "application/json"}))
      of "POST /lights":
        var host = ""
        for key, value in decodeQuery(req.url.query):
          if key == "to": host = value.strip
        if host notin known: known[host] = resolve(host)
        udp.sendLights(known[host], cast[Bytes](req.body))
        await req.respond(Http204, "")
      else: await req.respond(Http404, "Nothing here")
    except CatchableError as e:
      await req.respond(Http502, e.msg)

let
  lan = "--lan" in commandLineParams()
  server = newAsyncHttpServer(maxBody = 1 shl 18)
echo "Open http://localhost:8080", (if lan: ", or this computer's address from a phone" else: "")
waitFor server.serve(Port(8080), answer, if lan: "" else: "127.0.0.1")
