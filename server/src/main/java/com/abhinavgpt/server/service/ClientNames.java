package com.abhinavgpt.server.service;

import java.util.Locale;
import java.util.Set;

/** "Internal" marks time that is not client work. The app shows it as "Not client work". */
final class ClientNames {

    static final int MAX_LENGTH = 200;
    static final String NOT_CLIENT_WORK = "Internal";
    private static final Set<String> RESERVED = Set.of("internal", "not client work");

    private ClientNames() {}

    static boolean isReserved(String name) {
        return RESERVED.contains(name.strip().toLowerCase(Locale.ROOT));
    }

    static String clean(String name) {
        return isReserved(name) ? NOT_CLIENT_WORK : name.strip();
    }
}
