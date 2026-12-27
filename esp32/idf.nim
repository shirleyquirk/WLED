## The ESP-IDF surface this proof needs, bound directly to the C headers.
type
  EspErr* = cint
  HttpdHandle* = pointer
  HttpdReq* {.importc: "httpd_req_t", header: "esp_http_server.h", incompleteStruct.} = object
    content_len*: csize_t
  HttpdMethod* {.importc: "httpd_method_t", header: "esp_http_server.h".} = distinct cint
  HttpdUri* {.importc: "httpd_uri_t", header: "esp_http_server.h", bycopy.} = object
    uri*: cstring
    `method`*: HttpdMethod
    handler*: proc (r: ptr HttpdReq): EspErr {.cdecl.}
  HttpdConfig* {.importc: "httpd_config_t", header: "esp_http_server.h", bycopy.} = object
    stack_size*: csize_t
    max_uri_handlers*: uint16
  SockAddrIn* {.importc: "struct sockaddr_in", header: "lwip/sockets.h", bycopy.} = object
    sin_family*: uint8
    sin_port*: uint16
var
  HTTP_GET* {.importc, header: "esp_http_server.h".}: HttpdMethod
  HTTP_POST* {.importc, header: "esp_http_server.h".}: HttpdMethod
  HTTPD_400_BAD_REQUEST* {.importc, header: "esp_http_server.h".}: cint
  HTTPD_413_CONTENT_TOO_LARGE* {.importc, header: "esp_http_server.h".}: cint
proc defaultHttpd*(): HttpdConfig =
  {.emit: "httpd_config_t c_ = HTTPD_DEFAULT_CONFIG(); `result` = c_;".}  # brace macro, not an expression
proc httpd_start*(h: ptr HttpdHandle, c: ptr HttpdConfig): EspErr {.importc, header: "esp_http_server.h".}
proc httpd_register_uri_handler*(h: HttpdHandle, u: ptr HttpdUri): EspErr {.importc, header: "esp_http_server.h".}
proc httpd_req_recv*(r: ptr HttpdReq, b: ptr char, n: csize_t): cint {.importc, header: "esp_http_server.h".}
proc httpd_resp_set_type*(r: ptr HttpdReq, t: cstring): EspErr {.importc, header: "esp_http_server.h".}
proc httpd_resp_send*(r: ptr HttpdReq, b: cstring, n: int): EspErr {.importc, header: "esp_http_server.h".}
proc httpd_resp_send_err*(r: ptr HttpdReq, code: cint, m: cstring): EspErr {.importc, header: "esp_http_server.h".}
proc socket*(a, b, c: cint): cint {.importc: "lwip_socket", header: "lwip/sockets.h".}
proc bindSock*(s: cint, a: pointer, n: cint): cint {.importc: "lwip_bind", header: "lwip/sockets.h".}
proc recvBuf*(s: cint, b: pointer, n: csize_t, f: cint): int {.importc: "lwip_recv", header: "lwip/sockets.h".}
proc htons*(x: uint16): uint16 {.importc: "lwip_htons", header: "lwip/sockets.h".}
proc esp_timer_get_time*(): int64 {.importc, header: "esp_timer.h".}
proc esp_get_free_heap_size*(): uint32 {.importc, header: "esp_system.h".}
proc nvs_flash_init*(): EspErr {.importc, header: "nvs_flash.h".}
proc esp_netif_init*(): EspErr {.importc, header: "esp_netif.h".}
proc esp_event_loop_create_default*(): EspErr {.importc, header: "esp_event.h".}
proc example_connect*(): EspErr {.importc, header: "protocol_examples_common.h".}
proc cycles*(): uint32 {.importc: "esp_cpu_get_cycle_count", header: "esp_cpu.h".}
proc vTaskDelay*(t: uint32) {.importc, header: "freertos/task.h".}
proc startTask*(fn: proc (p: pointer) {.cdecl.}, name: cstring, stack: uint32, arg: pointer, prio: cint, h: pointer): cint {.importc: "xTaskCreate", header: "freertos/task.h".}
