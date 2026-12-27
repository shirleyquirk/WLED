#pragma once
#include <stdint.h>
typedef uint8_t byte;
#define PROGMEM
#define FRAMETIME 23
#define SEGLEN SEGMENT.n
#define SEGENV SEGMENT
#define RGBW32(r,g,b,w) (uint32_t((byte(w)<<24)|(byte(r)<<16)|(byte(g)<<8)|(byte(b))))
static inline uint8_t scale8(uint8_t i,uint8_t s){return((int)i*(1+(int)s))>>8;}
static inline uint16_t scale16(uint16_t i,uint16_t s){return((uint32_t)i*(1+(uint32_t)s))>>16;}
static inline uint8_t qadd8(uint8_t i,uint8_t j){unsigned t=i+j;return t>255?255:t;}
struct CRGB{uint8_t r,g,b;CRGB()=default;CRGB(uint8_t a,uint8_t c,uint8_t d):r(a),g(c),b(d){}CRGB(uint32_t c):r(c>>16),g(c>>8),b(c){}
 CRGB&operator+=(const CRGB&o){r=qadd8(r,o.r);g=qadd8(g,o.g);b=qadd8(b,o.b);return*this;}
 uint8_t getAverageLight()const{return((r+g+b)*21846)>>16;}
};
typedef const uint32_t TProgmemRGBPalette16[16];
struct CRGBPalette16{CRGB e[16];CRGBPalette16(TProgmemRGBPalette16&p){for(int i=0;i<16;i++)e[i]=CRGB(p[i]);}const CRGB&operator[](int i)const{return e[i];}};
enum TBlendType{NOBLEND,LINEARBLEND,LINEARBLEND_NOWRAP};
struct Seg{uint8_t*out;unsigned n;uint8_t speed,intensity,palette;uint16_t aux0,aux1;uint32_t step;void setPixelColor(int i,CRGB c){out[i*3]=c.r;out[i*3+1]=c.g;out[i*3+2]=c.b;}};
static Seg SEGMENT;struct Strip{uint32_t now;};static Strip strip;
#define SEGPALETTE CRGBPalette16(pacifica_palette_1_p)
uint16_t beat88(uint16_t,uint32_t timebase=0);uint16_t beat16(uint16_t,uint32_t timebase=0);uint8_t beat8(uint16_t,uint32_t timebase=0);
uint16_t beatsin88_t(uint16_t,uint16_t l=0,uint16_t h=65535,uint32_t t=0,uint16_t p=0);uint16_t beatsin16_t(uint16_t,uint16_t l=0,uint16_t h=65535,uint32_t t=0,uint16_t p=0);uint8_t beatsin8_t(uint16_t,uint8_t l=0,uint8_t h=255,uint32_t t=0,uint8_t p=0);
