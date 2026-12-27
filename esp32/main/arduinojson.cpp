#include <string.h>
#include "esp_system.h"
#define ARDUINOJSON_DECODE_UNICODE 0
#include "ArduinoJson-v6.h"
static StaticJsonDocument<32767> gDoc;   // the size and kind stock WLED uses without PSRAM
extern "C" bool aj_parse(const char*t,size_t n,int32_t*bri,int32_t*fx,int32_t*sx,int*held){
  gDoc.clear(); if(deserializeJson(gDoc,t,n))return false; *held=esp_get_free_heap_size();
  JsonObject r=gDoc.as<JsonObject>(); *bri=r["bri"]|0; for(JsonObject g:r["seg"].as<JsonArray>()){*fx=g["fx"]|0;*sx=g["sx"]|0;} return true;}
static JsonArray segs;
extern "C" void aj_begin(){gDoc.clear();}
extern "C" void aj_root(bool on,int32_t b,int32_t t){JsonObject r=gDoc.to<JsonObject>();r["on"]=on;r["bri"]=b;r["transition"]=t;segs=r.createNestedArray("seg");}
extern "C" void aj_seg(const int32_t*i,const bool*b,const char*n){JsonObject g=segs.createNestedObject();
  g["id"]=i[0];g["start"]=i[1];g["stop"]=i[2];g["len"]=i[3];g["grp"]=i[4];g["spc"]=i[5];g["of"]=i[6];g["on"]=b[0];g["frz"]=b[1];
  g["bri"]=i[7];g["cct"]=i[8];g["set"]=i[9];g["lc"]=i[10];g["n"]=n;
  JsonArray c=g.createNestedArray("col");for(int k=0;k<3;k++){JsonArray x=c.createNestedArray();for(int j=0;j<3;j++)x.add(i[18+k*3+j]);}
  g["fx"]=i[11];g["sx"]=i[12];g["ix"]=i[13];g["pal"]=i[14];g["c1"]=i[15];g["c2"]=i[16];g["c3"]=i[17];g["sel"]=b[2];g["rev"]=b[3];g["mi"]=b[4];}
extern "C" int aj_end(char*o,int n){return serializeJson(gDoc,o,n);}
