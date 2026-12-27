// Same IDF pieces, no Nim: what the platform alone costs.
#include "esp_http_server.h"
#include "nvs_flash.h"
#include "esp_netif.h"
#include "esp_event.h"
#include "esp_timer.h"
#include "esp_system.h"
#include "lwip/sockets.h"
#include "protocol_examples_common.h"
#include <stdio.h>
extern void cpp_pacifica(uint8_t*,unsigned,uint32_t,uint8_t,uint8_t,uint16_t*,uint16_t*,uint32_t*);
static uint8_t px[900];
static esp_err_t info(httpd_req_t*r){char b[128];int n=snprintf(b,sizeof b,"{\"freeheap\":%u}",(unsigned)esp_get_free_heap_size());return httpd_resp_send(r,b,n);}
void app_main(void){printf("heap at start %u\n",(unsigned)esp_get_free_heap_size());nvs_flash_init();esp_netif_init();esp_event_loop_create_default();example_connect();
 httpd_handle_t h;httpd_config_t c=HTTPD_DEFAULT_CONFIG();c.stack_size=8192;httpd_start(&h,&c);httpd_uri_t u={.uri="/json/info",.method=HTTP_GET,.handler=info};httpd_register_uri_handler(h,&u);
 int s=socket(2,2,0);char b[1500];struct sockaddr_in a={.sin_family=2,.sin_port=htons(4048)};bind(s,(void*)&a,sizeof a);uint16_t x=0,y=0;uint32_t z=0;
 printf("READY heap %u\n",(unsigned)esp_get_free_heap_size());
 for(;;){recv(s,b,sizeof b,0);cpp_pacifica(px,300,esp_timer_get_time()/1000,128,128,&x,&y,&z);}}
