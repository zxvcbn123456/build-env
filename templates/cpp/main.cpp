#include <iostream>
#include <string>

int main(int argc, char** argv) {
    std::string who = argc > 1 ? argv[1] : "build-env";
    std::cout << "hello from cpp, " << who << "\n";
    return 0;
}
