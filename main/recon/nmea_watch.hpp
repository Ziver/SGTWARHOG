#pragma once
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace warhog::recon {
// Evidence for the screen while there is no fix: is anything arriving, is it
// readable, and how many satellites does the receiver report in view.
class NmeaWatch {
public:
    void feed(uint8_t byte, uint64_t now) {
        lastByteMs_ = now;
        heard_ = true;
        if (byte == '$') { line_[0] = '$'; length_ = 1; return; }
        if (!length_) return;
        if (byte == '\r' || byte == '\n') { line_[length_] = 0; length_ = 0; sentence(now); return; }
        if (length_ + 1 >= sizeof(line_)) { length_ = 0; return; }
        line_[length_++] = char(byte);
    }
    // At most 19 characters, the width of the Recon GPS card.
    void describe(char *out, size_t size, uint64_t now) const {
        constexpr uint64_t Recent = 5000;
        if (!heard_ || now - lastByteMs_ > Recent) snprintf(out, size, "NO GPS DATA");
        else if (!read_ || now - lastSentenceMs_ > Recent) snprintf(out, size, "GPS UNREADABLE");
        else {
            unsigned seen = 0;
            for (unsigned n : inView_) seen += n;
            snprintf(out, size, "NO FIX / %u SEEN", seen > 99 ? 99 : seen);
        }
    }
private:
    void sentence(uint64_t now) {
        const char *star = strchr(line_, '*');
        if (!star || strlen(star) != 3) return;
        uint8_t sum = 0;
        for (const char *p = line_ + 1; p < star; ++p) sum ^= uint8_t(*p);
        char *end;
        if (strtoul(star + 1, &end, 16) != sum || *end) return;
        read_ = true;
        lastSentenceMs_ = now;
        if (star - line_ < 8 || memcmp(line_ + 3, "GSV,", 4) != 0) return;
        const char *field = line_;
        for (int i = 0; i < 3; ++i) {
            field = strchr(field, ',');
            if (!field) return;
            ++field;
        }
        static constexpr char Talkers[][3] = {"GP", "BD", "GB", "GL", "GA"};
        for (int i = 0; i < 5; ++i)
            if (memcmp(line_ + 1, Talkers[i], 2) == 0) inView_[i] = uint8_t(atoi(field));
    }
    char line_[128] = {};
    size_t length_ = 0;
    uint8_t inView_[5] = {};
    bool heard_ = false, read_ = false;
    uint64_t lastByteMs_ = 0, lastSentenceMs_ = 0;
};
} // namespace warhog::recon
