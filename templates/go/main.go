package main

import (
	"fmt"
	"os"
)

func main() {
	who := "build-env"
	if len(os.Args) > 1 {
		who = os.Args[1]
	}
	fmt.Printf("hello from go, %s\n", who)
}
