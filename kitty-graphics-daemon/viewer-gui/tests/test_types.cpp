#include "types.h"
#include <cassert>
#include <cstdio>

void test_parse_valid() {
    auto e = ImageEntry::from_path("/tmp/1709000000000-auth-flow.png");
    assert(e.has_value());
    assert(e->label == "auth flow");
    assert(e->timestamp_ms == 1709000000000ULL);
    assert(e->path == "/tmp/1709000000000-auth-flow.png");
    std::printf("PASS: test_parse_valid\n");
}

void test_parse_jpeg() {
    auto e = ImageEntry::from_path("/tmp/1709000000000-diagram.jpg");
    assert(e.has_value());
    assert(e->label == "diagram");
    std::printf("PASS: test_parse_jpeg\n");
}

void test_parse_bad_name() {
    auto e = ImageEntry::from_path("/tmp/bad-name.png");
    assert(!e.has_value());
    std::printf("PASS: test_parse_bad_name\n");
}

void test_parse_bad_ext() {
    auto e = ImageEntry::from_path("/tmp/1709000000000-test.txt");
    assert(!e.has_value());
    std::printf("PASS: test_parse_bad_ext\n");
}

void test_parse_md_rejected() {
    auto e = ImageEntry::from_path("/tmp/1709000000000-doc.md");
    assert(!e.has_value());
    std::printf("PASS: test_parse_md_rejected\n");
}

void test_display_time_format() {
    auto e = ImageEntry::from_path("/tmp/1709000000000-test.png");
    assert(e.has_value());
    assert(e->display_time.size() == 5);
    assert(e->display_time[2] == ':');
    std::printf("PASS: test_display_time_format (%s)\n", e->display_time.c_str());
}

int main() {
    test_parse_valid();
    test_parse_jpeg();
    test_parse_bad_name();
    test_parse_bad_ext();
    test_parse_md_rejected();
    test_display_time_format();
    std::printf("All tests passed.\n");
    return 0;
}
