// Offline benchmark only. Reads the same normalized traces as main.swift --replay.
#include <swipetype/GestureEngine.h>
#include <iostream>
#include <sstream>

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    swipetype::KeyboardLayout layout;
    layout.languageTag = "en-US";
    layout.layoutWidth = 290;
    layout.layoutHeight = 156;
    const std::string rows[] = {"qwertyuiop", "asdfghjkl", "zxcvbnm"};
    const float offset[] = {0.5, 1, 2};
    for (int row = 0; row < 3; ++row) {
        int column = 0;
        for (char c : rows[row]) {
            layout.keys.emplace_back(std::string(1, c), c, (offset[row] + column++) * 29,
                                     (row + 0.5f) * 52, 24, 46);
        }
    }
    swipetype::GestureEngine engine;
    // The default transition count discards long swipes across intermediate keys.
    swipetype::ScoringConfig config;
    config.lengthFilterTolerance = 64;
    engine.configure(config);
    if (!engine.init(layout, argv[1])) return 2;
    for (std::string line; std::getline(std::cin, line);) {
        std::istringstream input(line);
        std::string word, previous;
        input >> word >> previous;
        swipetype::RawGesturePath path;
        swipetype::GesturePoint p;
        while (input >> p.x >> p.y >> p.timestamp)
            path.points.emplace_back(p.x * 290, p.y * 156, p.timestamp);
        auto results = engine.recognize(path, 3);
        int rank = 0;
        for (size_t i = 0; i < results.size(); ++i)
            if (results[i].word == word) rank = i + 1;
        std::cout << rank << '\n';
    }
}
