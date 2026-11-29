package com.example;

public class Hello {
    public static void main(String[] args) {
        String who = args.length > 0 ? args[0] : "build-env";
        System.out.println("hello from java, " + who);
    }
}
