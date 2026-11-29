import sys


def greet(name: str = "build-env") -> str:
    return f"hello from python, {name}"


if __name__ == "__main__":
    print(greet(sys.argv[1] if len(sys.argv) > 1 else "build-env"))
