#include "engine.h"

#include <fstream>
#include <iostream>
#include <iterator>
#include <memory>
#include <string>
#include <cstdlib>

int main(int argc, char** argv) {
    if (argc < 3) {
        std::cerr << "Usage: lingora_smoke MODEL.gguf PROMPT.txt [PROMPT.txt ...]\n";
        return 2;
    }
    const std::unique_ptr<void, decltype(&lingora_close)> session(
        lingora_load(argv[1]), lingora_close);
    if (!session) {
        std::cerr << lingora_error() << '\n';
        return 1;
    }
    const bool framed = std::getenv("LINGORA_SMOKE_FRAMED") != nullptr;
    for (int index = 2; index < argc; ++index) {
        std::ifstream input(argv[index], std::ios::binary);
        if (!input) {
            std::cerr << "Could not open the UTF-8 prompt.\n";
            return 2;
        }
        const std::string prompt(std::istreambuf_iterator<char>(input), {});
        if (lingora_begin(session.get(), prompt.c_str()) != 0) {
            std::cerr << lingora_error() << '\n';
            return 1;
        }
        uint8_t output[8192];
        bool produced_text = false;
        for (;;) {
            const int size = lingora_next(session.get(), output, sizeof(output));
            if (size == -1) break;
            if (size < -1) {
                std::cerr << lingora_error() << '\n';
                return 1;
            }
            produced_text |= size > 0;
            std::cout.write(reinterpret_cast<const char*>(output), size);
        }
        if (!produced_text || !std::cout) return 1;
        if (framed) {
            std::cout << '\x1e';
        } else {
            std::cout << std::endl;
        }
    }
    return 0;
}
