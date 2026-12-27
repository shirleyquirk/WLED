#include "shim.h"
int16_t sin16_t(uint16_t theta) {
  const bool neg = (theta & 0x8000u) != 0;
  uint32_t q = theta & 0x7FFFu;
  if (q > 0x4000u) q = 0x8000u - q;           // fold to [0, 0x4000] == [0, pi/2]
  const uint32_t q2 = (q * q) >> 12;          // u^2 in Q16 [0..65536]
  uint32_t t = 5221u   - ((295u * q2) >> 16);
  t          = 42332u  - ((t    * q2) >> 16);
  t          = 102939u - ((t    * q2) >> 16);
  const int32_t y = (int32_t)((q * t + 16384u) >> 15);
  return neg ? (int16_t)-y : (int16_t)y;
}
uint8_t sin8_t(uint8_t theta) {
  uint32_t x = theta & 0x7Fu;
  uint32_t p = x * (128u - x);
  int32_t  v = (int32_t)(p * (101749u + (p << 3) - p));
  int32_t  sign = (int32_t)(int8_t)theta >> 7; // 0 if <128, -1 if >=128 (slli+srai on RV32)
  v = (v ^ sign) - sign;                       // branchless negate (xor+sub)
  return (uint8_t)((uint32_t)(0x20000000 + v) >> 22);
}
// for 120 BPM it would be 120*256 = 30720. If you just want to specify "120", use beat16() or beat8().
// timebase is the time offset of the wave from strip.now, the effect time that sync and the JSON "tb" move
uint16_t beat88(uint16_t beats_per_minute_88, uint32_t timebase) {
  return ((strip.now - timebase) * beats_per_minute_88 * 280) >> 16;
}

// Generates a 16-bit "sawtooth" wave at a given BPM
uint16_t beat16(uint16_t beats_per_minute, uint32_t timebase) {
  if (beats_per_minute < 256) beats_per_minute <<= 8;
  return beat88(beats_per_minute, timebase);
}

/// Generates an 8-bit "sawtooth" wave at a given BPM
uint8_t beat8(uint16_t beats_per_minute, uint32_t timebase) {
  return beat16(beats_per_minute, timebase) >> 8;
}

// Generates a 16-bit sine wave at a given BPM that oscillates within a given range. see fastled for details.
uint16_t beatsin88_t(uint16_t beats_per_minute_88, uint16_t lowest, uint16_t highest, uint32_t timebase, uint16_t phase_offset) {
  uint16_t beat = beat88(beats_per_minute_88, timebase);
  uint16_t beatsin = (sin16_t( beat + phase_offset) + 32768);
  uint16_t rangewidth = highest - lowest;
  uint16_t scaledbeat = scale16(beatsin, rangewidth);
  uint16_t result = lowest + scaledbeat;
  return result;
}

// Generates a 16-bit sine wave at a given BPM that oscillates within a given range. see fastled for details.
uint16_t beatsin16_t(uint16_t beats_per_minute, uint16_t lowest, uint16_t highest, uint32_t timebase, uint16_t phase_offset) {
  uint16_t beat = beat16(beats_per_minute, timebase);
  uint16_t beatsin = sin16_t(beat + phase_offset) + 32768;
  uint16_t rangewidth = highest - lowest;
  uint16_t scaledbeat = scale16(beatsin, rangewidth);
  uint16_t result = lowest + scaledbeat;
  return result;
}

// Generates an 8-bit sine wave at a given BPM that oscillates within a given range. see fastled for details.
uint8_t beatsin8_t(uint16_t beats_per_minute, uint8_t lowest, uint8_t highest, uint32_t timebase, uint8_t phase_offset) {
  uint8_t beat = beat8(beats_per_minute, timebase);
  uint8_t beatsin = sin8_t(beat + phase_offset);
  uint8_t rangewidth = highest - lowest;
  uint8_t scaledbeat = scale8(beatsin, rangewidth);
  uint8_t result = lowest + scaledbeat;
  return result;
}
uint32_t ColorFromPalette(const CRGBPalette16& pal, unsigned index, uint8_t brightness, TBlendType blendType) {
  if (blendType == LINEARBLEND_NOWRAP) {
    index = (index * 0xF0) >> 8; // Blend range is affected by lo4 blend of values, remap to avoid wrapping
  }
  unsigned hi4 = byte(index) >> 4;
  unsigned lo4 = (index & 0x0F);
  const CRGB* entry = (CRGB*)&(pal[0]) + hi4;
  unsigned red1   = entry->r;
  unsigned green1 = entry->g;
  unsigned blue1  = entry->b;
  if (lo4 && blendType != NOBLEND) {
    if (hi4 == 15) entry = &(pal[0]);
    else ++entry;
    unsigned f2 = (lo4 << 4);
    unsigned f1 = 256 - f2;
    red1   = (red1   * f1 + (unsigned)entry->r * f2) >> 8; // note: using color_blend() is slower
    green1 = (green1 * f1 + (unsigned)entry->g * f2) >> 8;
    blue1  = (blue1  * f1 + (unsigned)entry->b * f2) >> 8;
  }
  if (brightness < 255) { // note: zero checking could be done to return black but that is hardly ever used so it is omitted
    // actually same as color_fade(), using color_fade() is slower
    uint32_t scale = brightness + 1; // adjust for rounding (bitshift)
    red1   = (red1   * scale) >> 8;
    green1 = (green1 * scale) >> 8;
    blue1  = (blue1  * scale) >> 8;
  }
  return RGBW32(red1,green1,blue1,0);
}
static CRGB pacifica_one_layer(uint16_t i, const CRGBPalette16& p, uint16_t cistart, uint16_t wavescale, uint8_t bri, uint16_t ioff)
{
  unsigned ci = cistart;
  unsigned waveangle = ioff;
  unsigned wavescale_half = (wavescale >> 1) + 20;

  waveangle += ((120 + SEGMENT.intensity) * i); //original 250 * i
  unsigned s16 = sin16_t(waveangle) + 32768;
  unsigned cs = scale16(s16, wavescale_half) + wavescale_half;
  ci += (cs * i);
  unsigned sindex16 = sin16_t(ci) + 32768;
  unsigned sindex8 = scale16(sindex16, 240);
  return CRGB(ColorFromPalette(p, sindex8, bri, LINEARBLEND));
}
void mode_pacifica()
{
  static const TProgmemRGBPalette16 pacifica_palette_1_p PROGMEM =
    { 0x002229, 0x001E2F, 0x001934, 0x001938, 0x00143F, 0x001443, 0x00B047, 0x00B04C,  // note: palettes are gamma inverted using gamma 2.0 to get closer to pre 16.0 looks
      0x00004F, 0x000054, 0x000062, 0x00006F, 0x00007A, 0x000085, 0x47938A, 0x64D08E };
  static const TProgmemRGBPalette16 pacifica_palette_2_p PROGMEM =
    { 0x002229, 0x001E2F, 0x001934, 0x001938, 0x00143F, 0x001443, 0x00B047, 0x00B04C,
      0x00004F, 0x000054, 0x000062, 0x00006F, 0x00007A, 0x000085, 0x369B90, 0x4FDC9B };
  static const TProgmemRGBPalette16 pacifica_palette_3_p PROGMEM =
    { 0x00142C, 0x00193B, 0x002247, 0x002551, 0x002C5A, 0x002F63, 0x00346B, 0x003671,
      0x003B78, 0x003F7F, 0x00478E, 0x004D9C, 0x0054A9, 0x005AB4, 0x3F7FDC, 0x5A9CFF };

  CRGBPalette16 pacifica_palette_1 = SEGMENT.palette ? SEGPALETTE : CRGBPalette16(pacifica_palette_1_p);
  CRGBPalette16 pacifica_palette_2 = SEGMENT.palette ? SEGPALETTE : CRGBPalette16(pacifica_palette_2_p);
  CRGBPalette16 pacifica_palette_3 = SEGMENT.palette ? SEGPALETTE : CRGBPalette16(pacifica_palette_3_p);

  // Increment the four "color index start" counters, one for each wave layer.
  // Each is incremented at a different speed, and the speeds vary over time.
  unsigned sCIStart1 = SEGENV.aux0, sCIStart2 = SEGENV.aux1, sCIStart3 = SEGENV.step & 0xFFFF, sCIStart4 = (SEGENV.step >> 16);
  uint32_t deltams = (FRAMETIME >> 2) + ((FRAMETIME * SEGMENT.speed) >> 7);
  uint64_t deltat = (strip.now >> 2) + (((uint64_t)strip.now * SEGMENT.speed) >> 7);
  // temporarily override strip.now for beat function speed scaling
  uint32_t properStripNow = strip.now;
  strip.now = deltat;

  unsigned speedfactor1 = beatsin16_t(3, 179, 269);
  unsigned speedfactor2 = beatsin16_t(4, 179, 269);
  uint32_t deltams1 = (deltams * speedfactor1) / 256;
  uint32_t deltams2 = (deltams * speedfactor2) / 256;
  uint32_t deltams21 = (deltams1 + deltams2) / 2;
  sCIStart1 += (deltams1 * beatsin88_t(1011,10,13));
  sCIStart2 -= (deltams21 * beatsin88_t(777,8,11));
  sCIStart3 -= (deltams1 * beatsin88_t(501,5,7));
  sCIStart4 -= (deltams2 * beatsin88_t(257,4,6));
  SEGENV.aux0 = sCIStart1; SEGENV.aux1 = sCIStart2;
  SEGENV.step = (sCIStart4 << 16) | (sCIStart3 & 0xFFFF);

  // Clear out the LED array to a dim background blue-green
  //SEGMENT.fill(132618);

  unsigned basethreshold = beatsin8_t( 9, 55, 65);
  unsigned wave = beat8( 7 );

  for (unsigned i = 0; i < SEGLEN; i++) {
    CRGB c = CRGB(2, 6, 10);
    // Render each of four layers, with different scales and speeds, that vary over time
    c += pacifica_one_layer(i, pacifica_palette_1, sCIStart1, beatsin16_t(3, 11 * 256, 14 * 256), beatsin8_t(10, 70, 130), 0-beat16(301));
    c += pacifica_one_layer(i, pacifica_palette_2, sCIStart2, beatsin16_t(4,  6 * 256,  9 * 256), beatsin8_t(17, 40,  80),   beat16(401));
    c += pacifica_one_layer(i, pacifica_palette_3, sCIStart3,                         6 * 256 , beatsin8_t(9, 10,38)   , 0-beat16(503));
    c += pacifica_one_layer(i, pacifica_palette_3, sCIStart4,                         5 * 256 , beatsin8_t(8, 10,28)   ,   beat16(601));

    // Add extra 'white' to areas where the four layers of light have lined up brightly
    unsigned threshold = scale8( sin8_t( wave), 20) + basethreshold;
    wave += 7;
    unsigned l = c.getAverageLight();
    if (l > threshold) {
      unsigned overage = l - threshold;
      unsigned overage2 = qadd8(overage, overage);
      c += CRGB(overage, overage2, qadd8(overage2, overage2));
    }

    //deepen the blues and greens  note: no longer needed with proper gamma in 16.0
    //c.blue  = scale8(c.blue,  145);
    //c.green = scale8(c.green, 200);
    //c |= CRGB( 2, 5, 7);

    SEGMENT.setPixelColor(i, c);
  }

  strip.now = properStripNow;
}
extern "C" void cpp_pacifica(uint8_t *out,unsigned n,uint32_t now,uint8_t speed,uint8_t intensity,uint16_t*a0,uint16_t*a1,uint32_t*st){
 SEGMENT.out=out;SEGMENT.n=n;SEGMENT.speed=speed;SEGMENT.intensity=intensity;SEGMENT.aux0=*a0;SEGMENT.aux1=*a1;SEGMENT.step=*st;strip.now=now;
 mode_pacifica();*a0=SEGMENT.aux0;*a1=SEGMENT.aux1;*st=SEGMENT.step;}
