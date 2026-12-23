#pragma once
/*
 * Dreambox: an effect that dreams. It plays the .drm files in WLED's file
 * system, made and uploaded by the dreambox page. The dreaming itself is in
 * lib/dreambox: C++ generated from Nim.
 *
 * Which dream: the one with the segment's name ("sea" plays /sea.drm), or if
 * there's none, whichever the Dream slider points at, in alphabetical order.
 */
#include "wled.h"
#include "dream.h"
#include <vector>
#include <algorithm>

class DreamboxUsermod : public Usermod {
 private:
  static constexpr size_t kSpare = 50000;         // heap to leave for Wi-Fi and the web pages
  static constexpr unsigned long kIdle = 3000;    // ms without use before the memory goes back

  uint8_t* memory = nullptr;                      // the file, then two frames
  int size = 0, cells = 0;                        // of the file, and of a frame
  int fps = 20;
  bool reversed = false;                          // the first light is the last cell
  uint8_t *last = nullptr, *next = nullptr;
  char playing[36] = "";                          // file in memory
  char problem[40] = "";                          // for the Info page
  unsigned long usedAt = 0, steppedAt = 0;
  volatile bool updating = false;                 // a firmware update wants the memory
  byte seenFiles = 0;                             // cacheInvalidate when we last looked
  byte seenSlider = 0;
  char seenName[33] = "";
  bool looked = false;

  static DreamboxUsermod* self;

  void forget() {
    free(memory);
    memory = last = next = nullptr;
    playing[0] = 0;
    size = cells = 0;
  }

  // Everything here runs in WLED's main loop, so nothing pulls the memory away
  // from under the effect.
  bool load(const String& path) {
    forget();
    File file = WLED_FS.open(path, "r");
    if (!file) return fail("can't open it");
    const size_t bytes = file.size();
    if (bytes < 32 || bytes > 120000) return file.close(), fail("not a dream");
    uint8_t head[10];
    if (file.read(head, sizeof(head)) != sizeof(head)) return file.close(), fail("can't read it");
    const size_t frame = head[8] | head[9] << 8;
    if (frame > bytes) return file.close(), fail("not a dream");
    const size_t need = bytes + 2 * frame;
    if (ESP.getFreeHeap() < need + kSpare) return file.close(), fail("not enough memory");
    memory = (uint8_t*)malloc(need);
    if (!memory) return file.close(), fail("not enough memory in one piece");
    file.seek(0);
    const bool whole = file.read(memory, bytes) == bytes;
    file.close();
    if (!whole || dreamOpen(memory, bytes, esp_random()) != int(frame)) return forget(), fail("damaged file");
    size = bytes;
    cells = frame;
    const int speed = dreamSpeed(memory, size);
    fps = abs(speed);
    reversed = speed < 0;
    last = memory + size;
    next = last + cells;
    dreamNoise(last, cells);
    dreamStep(memory, size, last, cells, next, cells);
    steppedAt = strip.now;
    strlcpy(playing, path.c_str(), sizeof(playing));
    problem[0] = 0;
    return true;
  }

  bool fail(const char* why) {
    strlcpy(problem, why, sizeof(problem));
    return false;
  }

  String choose(const char* name, byte slider) {
    std::vector<String> found;
    File root = WLED_FS.open("/", "r");
    for (File f = root.openNextFile(); f; f = root.openNextFile()) {
      String path = f.name();
      if (path.charAt(0) != '/') path = '/' + path;
      if (path.endsWith(".drm")) found.push_back(path);
      f.close();
    }
    root.close();
    if (found.empty()) return String();
    const String wanted = String('/') + name + ".drm";
    for (const String& path : found) if (path.equalsIgnoreCase(wanted)) return path;
    std::sort(found.begin(), found.end());
    return found[slider * found.size() / 256];
  }

  // Only look at the file system when something might have changed.
  bool ready() {
    const char* name = SEGMENT.name ? SEGMENT.name : "";
    if (!looked || seenFiles != cacheInvalidate || seenSlider != SEGMENT.intensity ||
        strncmp(seenName, name, sizeof(seenName) - 1) != 0) {
      const bool newFiles = seenFiles != cacheInvalidate;
      looked = true;
      seenFiles = cacheInvalidate;
      seenSlider = SEGMENT.intensity;
      strlcpy(seenName, name, sizeof(seenName));
      const String path = choose(name, SEGMENT.intensity);
      if (path.length() == 0) { forget(); return fail("no .drm files yet"); }
      if (newFiles || !path.equals(playing)) load(path);
    }
    return memory != nullptr;
  }

  uint32_t colourOf(int level) {
    if (SEGMENT.check1) return SEGMENT.color_from_palette(level * 255 / 6, false, false, 0);
    return gamma32(dreamColour(memory, size, level));
  }

  uint16_t show() {
    usedAt = millis();
    if (updating || !ready()) { SEGMENT.fill(BLACK); return FRAMETIME; }

    // Speed: the middle is the speed it was made for, the ends are 4x either way.
    const float pace = powf(4.0f, (SEGMENT.speed - 128) / 128.0f);
    const float wait = 1000.0f / (fps * pace);
    float along = (strip.now - steppedAt) / wait;
    if (along < 0 || along >= 1) {
      std::swap(last, next);
      dreamStep(memory, size, last, cells, next, cells);
      steppedAt = strip.now;                      // late frames are dropped, not caught up
      along = 0;
    }

    // The dream is slower than the lights, so fade from each frame to the next.
    uint32_t colour[7];
    for (int v = 0; v < 7; v++) colour[v] = colourOf(v);
    const int lights = SEGLEN;
    const uint8_t fade = along * 255;
    for (int i = 0; i < lights; i++) {
      const int cell = reversed ? cells - 1 - i : i;
      if (cell < 0 || cell >= cells) { SEGMENT.setPixelColor(i, BLACK); continue; }
      SEGMENT.setPixelColor(i, color_blend(colour[last[cell]], colour[next[cell]], fade));
    }
    return FRAMETIME;
  }

  static uint16_t mode_dreambox() { return self ? self->show() : FRAMETIME; }

 public:
  void setup() override {
    static const char data[] PROGMEM = "Dreambox@!,Dream,,,,WLED palette;;!;1;sx=128,ix=0";
    self = this;
    strip.addEffect(255, &mode_dreambox, data);
  }

  void loop() override {
    if (memory && (updating || millis() - usedAt > kIdle)) { forget(); looked = false; }
  }

  void onUpdateBegin(bool begin) override { updating = begin; }

  void addToJsonInfo(JsonObject& root) override {
    JsonObject user = root["u"];
    if (user.isNull()) user = root.createNestedObject("u");
    JsonArray info = user.createNestedArray(F("Dreambox"));
    if (problem[0]) info.add(problem);
    else info.add(playing[0] ? playing + 1 : "asleep");
  }

  uint16_t getId() override { return USERMOD_ID_DREAMBOX; }
};

DreamboxUsermod* DreamboxUsermod::self = nullptr;
