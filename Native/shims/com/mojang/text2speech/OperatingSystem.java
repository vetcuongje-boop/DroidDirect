package com.mojang.text2speech;

import java.util.Locale;

/** Operating system enum matching Mojang text2speech without native hooks. */
public enum OperatingSystem {
    LINUX,
    WINDOWS,
    MAC_OS,
    UNSUPPORTED;

    public static OperatingSystem get() {
        String name = System.getProperty("os.name", "").toLowerCase(Locale.ROOT);
        if (name.contains("mac")) {
            return MAC_OS;
        }
        if (name.contains("linux")) {
            return LINUX;
        }
        if (name.contains("win")) {
            return WINDOWS;
        }
        return UNSUPPORTED;
    }
}
